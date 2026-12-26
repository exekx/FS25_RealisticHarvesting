-- ============================================================================
-- RHM_HarvestTracker.lua
-- Realistic Harvesting Mod - Server-Authoritative Field Trip & Fleet Tracker
-- ============================================================================
-- Technical architecture:
--   Tracks active field trip odometers, fleet statistics, multi-season history,
--   and farm-specific harvesting configuration.
--   Strictly server-authoritative in multiplayer/dedicated server environments.
--   Data is isolated by farmId and persisted to realisticHarvestingData.xml.
-- ============================================================================

RHM_HarvestTracker = {}
local HarvestTracker_mt = Class(RHM_HarvestTracker)

RHM_HarvestTracker.RANK_A = "A"
RHM_HarvestTracker.RANK_B = "B"
RHM_HarvestTracker.RANK_C = "C"
RHM_HarvestTracker.RANK_D = "D"

RHM_HarvestTracker.THRESHOLD_RANK_A = 1.5
RHM_HarvestTracker.THRESHOLD_RANK_B = 3.0
RHM_HarvestTracker.THRESHOLD_RANK_C = 4.5

function RHM_HarvestTracker.new()
    local self = setmetatable({}, HarvestTracker_mt)
    self.farms = {}
    self.timeSinceLastSync = 0
    self.syncInterval = 1000 -- 1 second interval for delta broadcast
    self.isDirty = false
    self.dataVersion = 1
    return self
end

function RHM_HarvestTracker:markDataDirty()
    self.dataVersion = (self.dataVersion or 0) + 1
end

-- Only changed menu records enter the periodic network payload.
function RHM_HarvestTracker:getPendingFarmSync(farmId)
    self.pendingFarmSync = self.pendingFarmSync or {}
    local pending = self.pendingFarmSync[farmId]
    if not pending then
        pending = { combineTrips = {}, fieldStats = {}, fleetStats = {}, yearlyStats = {} }
        self.pendingFarmSync[farmId] = pending
    end
    self.isDirty = true
    self.dataVersion = (self.dataVersion or 0) + 1
    return pending
end

local function hasFarmManagementRights(farmId, user)
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return false
    end
    if not (g_currentMission and g_currentMission.missionDynamicInfo.isMultiplayer) then
        return true
    end
    if not user then return true end
    local userId = (user.getId and user:getId()) or user.userId
    -- If user belongs to this farm:
    if user.farmId and user.farmId == farmId then
        return true
    end
    -- Allow server master/admin user:
    if (user.getIsMasterUser and user:getIsMasterUser()) or user.isMasterUser then
        return true
    end
    if g_farmManager then
        local userFarm = (g_farmManager.getFarmForPlayer and g_farmManager:getFarmForPlayer(userId)) or (g_farmManager.getFarmByUserId and g_farmManager:getFarmByUserId(userId))
        if userFarm and userFarm.farmId == farmId then
            return true
        end
        local realFarm = g_farmManager:getFarmById(farmId)
        if realFarm then
            if realFarm.ownerUserId and realFarm.ownerUserId == userId then
                return true
            end
            if realFarm.isUserFarmManager and realFarm:isUserFarmManager(userId) then
                return true
            end
            if realFarm.getIsUserFarmManager and realFarm:getIsUserFarmManager(userId) then
                return true
            end
            if realFarm.isFarmManager and realFarm:isFarmManager(userId) then
                return true
            end
            if realFarm.isUserPlayer and realFarm:isUserPlayer(userId) then
                return true
            end
        end
    end
    return false
end

---EN: Resolves the specific combine harvester the local player is currently seated in or operating.
---    Handles direct combine driving, AI worker driving while player is in cab, passenger seating,
---    and carrier / tractor hierarchies with attached combines.
---UA: Визначає конкретний комбайн, в кабіні якого сидить або яким керує гравець.
---    Коректно обробляє ручне керування, наймита в кабіні, пасажира та складні причіпні системи.
function RHM_HarvestTracker.findPlayerEnteredCombine()
    -- 1. Try g_realisticHarvestManager.lastActiveCombine (continuously tracked by HUD frame loop)
    if g_realisticHarvestManager and g_realisticHarvestManager.lastActiveCombine then
        local c = g_realisticHarvestManager.lastActiveCombine
        local isEntered = (c.getIsEntered and c:getIsEntered())
            or (c.rootVehicle and c.rootVehicle.getIsEntered and c.rootVehicle:getIsEntered())
            or (c.spec_enterable and c.spec_enterable.isEntered)
        if isEntered then
            return c
        end
    end

    -- 2. Try controlled vehicle from manager, local player, or mission
    local controlled = nil
    if g_realisticHarvestManager and g_realisticHarvestManager.getControlledVehicle then
        controlled = g_realisticHarvestManager:getControlledVehicle()
    end
    if not controlled and g_currentMission then
        if g_currentMission.getControlledVehicle then
            controlled = g_currentMission:getControlledVehicle()
        elseif g_currentMission.controlledVehicle then
            controlled = g_currentMission.controlledVehicle
        end
    end
    if not controlled and g_localPlayer and g_localPlayer.getCurrentVehicle then
        controlled = g_localPlayer:getCurrentVehicle()
    end

    local function isTargetHarvester(veh)
        if not veh then return false end
        if veh.spec_rhm_Combine ~= nil 
           or veh.spec_combine ~= nil 
           or veh.spec_forageHarvester ~= nil 
           or veh.spec_cottonHarvester ~= nil
           or veh.spec_sugarCaneHarvester ~= nil
           or veh.spec_grapeHarvester ~= nil
           or veh.spec_oliveHarvester ~= nil
           or veh.spec_woodHarvester ~= nil then
            return true
        end
        if veh.specializations then
            if (Combine ~= nil and SpecializationUtil.hasSpecialization(Combine, veh.specializations))
               or (ForageHarvester ~= nil and SpecializationUtil.hasSpecialization(ForageHarvester, veh.specializations)) then
                return true
            end
        end
        return false
    end

    if controlled then
        local c = (RHM_Api and RHM_Api.findCombine and RHM_Api.findCombine(controlled))
        if c then return c end
        if isTargetHarvester(controlled) then return controlled end
    end

    -- 3. Scan all vehicles on the map for player entry.
    -- In FS25, when an AI worker is driving, controlledVehicle may be nil,
    -- but vehicle:getIsEntered() is ALWAYS true for the vehicle cab occupied by the local player!
    local vehicles = nil
    if g_currentMission then
        if g_currentMission.vehicles then
            vehicles = g_currentMission.vehicles
        elseif g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.getVehicles then
            vehicles = g_currentMission.vehicleSystem:getVehicles()
        elseif g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles then
            vehicles = g_currentMission.vehicleSystem.vehicles
        end
    end

    if vehicles then
        for _, v in pairs(vehicles) do
            if v and type(v) == "table" then
                local isEntered = false
                if v.getIsEntered and v:getIsEntered() then
                    isEntered = true
                elseif v.spec_enterable and v.spec_enterable.isEntered then
                    isEntered = true
                elseif v.rootVehicle and v.rootVehicle ~= v and v.rootVehicle.getIsEntered and v.rootVehicle:getIsEntered() then
                    isEntered = true
                end

                if isEntered then
                    local c = (RHM_Api and RHM_Api.findCombine and RHM_Api.findCombine(v))
                    if c then return c end
                    if isTargetHarvester(v) then return v end
                end
            end
        end
    end

    -- 4. If player is not entered in any vehicle, fallback to lastActiveCombine if valid
    if g_realisticHarvestManager and g_realisticHarvestManager.lastActiveCombine then
        return g_realisticHarvestManager.lastActiveCombine
    end

    return nil
end

---EN: Checks if a combine or key corresponds to a mission/contract rental machine.
---UA: Перевіряє, чи є комбайн або назва орендованою технікою під контракт/місію.
function RHM_HarvestTracker.isMissionCombine(combine, name, key)
    if combine then
        if VehiclePropertyState ~= nil and combine.propertyState ~= nil and combine.propertyState == VehiclePropertyState.MISSION then
            return true
        end
        if combine.getIsMissionWork and combine:getIsMissionWork() then
            return true
        end
        if combine.isMissionWork or combine.isMissionVehicle then
            return true
        end
    end
    local n = tostring(name or (combine and combine.getFullName and combine:getFullName()) or (combine and combine.getName and combine:getName()) or "")
    if n:find("^MR%s") or n:find("^MR_") or n:find("%[MR%]") or n:find("^MR%d") then
        return true
    end
    local k = tostring(key or (combine and combine.configFileName) or "")
    if k:find("^MR%s") or k:find("^MR_") or k:find("%[MR%]") or k:find("^MR%d") then
        return true
    end
    return false
end

---EN: Returns whether vehicle is rented via mission contract or leased from the shop.
---UA: Повертає, чи орендовано техніку під контракт (місію) або взято в лізинг у магазині.
function RHM_HarvestTracker.getVehicleRentalState(combine)
    if not combine then return false, false end
    local isMission = RHM_HarvestTracker.isMissionCombine(combine)
    local isLeased = false

    if not isMission then
        if VehiclePropertyState ~= nil and combine.propertyState ~= nil and combine.propertyState == VehiclePropertyState.LEASED then
            isLeased = true
        elseif combine.getIsLeased and combine:getIsLeased() then
            isLeased = true
        elseif combine.isLeased then
            isLeased = true
        end
    end

    return isMission, isLeased
end

---EN: Strips driver or AI worker suffixes (e.g. " (Helper A)", " (PlayerName)") appended by GIANTS getFullName()
---UA: Очищає суфікси водіїв та наймитів (наприклад " (Helper A)"), додані GIANTS getFullName()
function RHM_HarvestTracker.stripHelperSuffix(str)
    if not str or type(str) ~= "string" then return str end
    local cleaned = string.gsub(str, "%s*%b()$", "")
    if cleaned and cleaned ~= "" then
        return cleaned
    end
    return str
end

---EN: Prunes any orphaned contract/mission combines from farm fleet stats.
---UA: Очищає тимчасову контрактну/місійну техніку зі статистики парку ферми.
function RHM_HarvestTracker:pruneMissionFleetStats(farmId)
    if not g_currentMission:getIsServer() then return end
    local farm = self:getFarmData(farmId or 1)
    if farm and farm.fleetStats then
        local liveVehicles = (g_currentMission and g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles)
            or (g_currentMission and g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.getVehicles and g_currentMission.vehicleSystem:getVehicles())
            or (g_currentMission and g_currentMission.vehicles)
            or {}
        local liveKeys = {}
        local missionKeys = {}
        for _, veh in pairs(liveVehicles) do
            if type(veh) == "table" then
                local vKey = RHM_HarvestTracker.getMachineKey(veh)
                liveKeys[vKey] = true
                local k = veh.configFileName
                if k then liveKeys[k] = true end
                if veh.getFullName and veh:getFullName() then liveKeys[veh:getFullName()] = true end
                if veh.getName and veh:getName() then liveKeys[veh:getName()] = true end
                if RHM_HarvestTracker.isMissionCombine(veh) then
                    missionKeys[vKey] = true
                    local netId = (NetworkUtil and NetworkUtil.getObjectId and NetworkUtil.getObjectId(veh))
                        or (veh.rootVehicle and NetworkUtil and NetworkUtil.getObjectId and NetworkUtil.getObjectId(veh.rootVehicle))
                        or veh.id
                    if k and netId and type(netId) == "number" and netId > 0 then
                        missionKeys[string.format("%s_net%d", k, netId)] = true
                    end
                end
            end
        end

        for key, v in pairs(farm.fleetStats) do
            local isRentedOrMission = v.isMission or v.isLeased or v.isRental or RHM_HarvestTracker.isMissionCombine(nil, v.name, key)
            if isRentedOrMission then
                local isLive = liveKeys[key]
                if not isLive or RHM_HarvestTracker.isMissionCombine(nil, v.name, key) then
                    farm.fleetStats[key] = nil
                    if farm.combineTrips then
                        farm.combineTrips[key] = nil
                    end
                    local pending = self:getPendingFarmSync(farmId or 1)
                    pending.fleetStats = farm.fleetStats
                    pending.combineTrips = farm.combineTrips
                    pending.replaceFleetStats = true
                    pending.replaceCombineTrips = true
                end
            end
        end

        -- Prune orphaned machine odometers for vehicles no longer present on map,
        -- mission combines, and empty volatile _net keys
        if farm.combineTrips then
            for mKey, mTrip in pairs(farm.combineTrips) do
                mTrip.isActive = false
                local baseHash = string.match(mKey, "^([^#]+)") or mKey
                local baseNet = string.match(mKey, "^(.+)_net%d+$") or mKey
                local isEmptyNet = (mKey:find("_net%d+$") ~= nil)
                    and ((mTrip.harvestedLiters or 0) <= 0.1)
                    and ((mTrip.harvestedAreaHa or 0) <= 0.001)
                if missionKeys[mKey] or isEmptyNet or (not liveKeys[mKey] and not liveKeys[baseHash] and not liveKeys[baseNet]) then
                    farm.combineTrips[mKey] = nil
                    local pending = self:getPendingFarmSync(farmId or 1)
                    pending.fleetStats = farm.fleetStats
                    pending.combineTrips = farm.combineTrips
                    pending.replaceFleetStats = true
                    pending.replaceCombineTrips = true
                end
            end
        end

        -- Deduplicate and merge any legacy entries with AI helper names into their clean machine entry
        local fleetToRemove = {}
        local fleetToUpdate = {}
        for key, v in pairs(farm.fleetStats) do
            local cleanName = RHM_HarvestTracker.stripHelperSuffix(v.name or key)
            local cleanKey = RHM_HarvestTracker.stripHelperSuffix(key)
            if cleanKey ~= key or cleanName ~= v.name then
                local targetKey = cleanKey
                if targetKey == key then
                    v.name = cleanName
                    local pending = self:getPendingFarmSync(farmId or 1)
                    pending.fleetStats = farm.fleetStats
                    pending.replaceFleetStats = true
                else
                    fleetToUpdate[#fleetToUpdate + 1] = { key = key, targetKey = targetKey, cleanName = cleanName, entry = v }
                    fleetToRemove[#fleetToRemove + 1] = key
                end
            end
        end
        for _, item in ipairs(fleetToUpdate) do
            local v = item.entry
            if not farm.fleetStats[item.targetKey] then
                farm.fleetStats[item.targetKey] = {
                    name = item.cleanName,
                    workSeconds = v.workSeconds or 0,
                    totalHarvested = v.totalHarvested or 0,
                    totalLost = v.totalLost or 0
                }
            else
                local target = farm.fleetStats[item.targetKey]
                target.workSeconds = math.max(target.workSeconds or 0, v.workSeconds or 0)
                target.totalHarvested = math.max(target.totalHarvested or 0, v.totalHarvested or 0)
                target.totalLost = math.max(target.totalLost or 0, v.totalLost or 0)
            end
            farm.fleetStats[item.key] = nil
            local pending = self:getPendingFarmSync(farmId or 1)
            pending.fleetStats = farm.fleetStats
            pending.replaceFleetStats = true
        end
    end
end

---EN: Flushes any buffered harvest counters on active server combines before savegame serialization.
---UA: Скидає накопичені буфери жнив з активних комбайнів безпосередньо перед збереженням гри.
function RHM_HarvestTracker:flushActiveCombineBuffers()
    if not g_currentMission or not g_currentMission:getIsServer() then return end
    local vehicles = (g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles)
        or (g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.getVehicles and g_currentMission.vehicleSystem:getVehicles())
        or g_currentMission.vehicles
    if not vehicles then return end

    for _, veh in pairs(vehicles) do
        if type(veh) == "table" and veh.spec_rhm_Combine then
            local spec = veh.spec_rhm_Combine
            local bufL = spec._trackerLitersBuffer or 0
            if bufL > 0.01 then
                local areaSqm = spec._trackerAreaBuffer or 0
                local areaHa = areaSqm / 10000.0
                local massKg = spec._trackerMassBuffer or 0
                local dtMs = spec._trackerDtBuffer or 0
                local fieldId = (areaSqm > 0.01 and spec._lastDetectedFieldId)
                             or spec._lastHarvestFieldId
                             or spec._lastDetectedFieldId
                             or 0
                local farmId = (veh.getOwnerFarmId and veh:getOwnerFarmId()) or 1
                local loadCalc = spec.loadCalculator
                local lossReasons = (loadCalc and loadCalc.getLossBreakdown) and loadCalc:getLossBreakdown() or nil
                local totalLossPct = (spec.data and spec.data.cropLoss) or 0
                local wearLossPct = (lossReasons and lossReasons.wearPct) or 0
                local physicalLossPct = math.max(0, totalLossPct - wearLossPct)
                local lostL = (spec._pendingLostLiters and spec._pendingLostLiters > 0) and spec._pendingLostLiters or (bufL * (physicalLossPct / 100.0))
                local speedKmh = (veh.getLastSpeed and veh:getLastSpeed()) or 0
                local loadRatio = (loadCalc and loadCalc.engineLoad) or 0

                spec._trackerLitersBuffer = 0
                spec._trackerMassBuffer = 0
                spec._trackerAreaBuffer = 0
                spec._trackerDtBuffer = 0
                spec._pendingLostLiters = 0

                self:onCombineHarvestTick(veh, farmId, bufL, massKg, areaHa, fieldId, totalLossPct, lossReasons, speedKmh, loadRatio, dtMs, lostL)
            end
        end
    end
end

---EN: Marks scanned field crop caches stale when in-game day or growth period advances.
---UA: Позначає кеш стану культур як застарілий при зміні ігрового дня або періоду росту.
function RHM_HarvestTracker:onWorldTimeChanged()
    for _, farm in pairs(self.farms or {}) do
        if farm.scannedFields then
            for _, sf in pairs(farm.scannedFields) do
                sf.lastScannedMs = 0
            end
        end
    end
end

---EN: Resolves a unique, persistent key for a combine machine instance
---UA: Визначає унікальний, постійний ключ для конкретного екземпляра комбайна
function RHM_HarvestTracker.getMachineKey(combine)
    if not combine then return "Harvester" end
    local spec = combine.spec_rhm_Combine
    if spec and spec.machineId and spec.machineId ~= "" and not spec.machineId:find("#%d+$") and not spec.machineId:find("_net%d+$") then
        return spec.machineId
    end

    local rawName = (combine.getFullName and combine:getFullName()) or (combine.getName and combine:getName()) or "Harvester"
    local cleanName = RHM_HarvestTracker.stripHelperSuffix(rawName)
    local baseKey = combine.configFileName or cleanName

    -- Primary: GIANTS Engine 10 native persistent uniqueId (from vehicles.xml)
    local uId = combine.uniqueId or (combine.rootVehicle and combine.rootVehicle.uniqueId)
    local machineKey = nil
    if uId and uId ~= "" then
        machineKey = string.format("%s_%s", baseKey, tostring(uId))
    else
        local license = (combine.getLicensePlateText and combine:getLicensePlateText()) or ""
        if license ~= "" then
            machineKey = string.format("%s_%s", baseKey, license)
        else
            -- Synchronized network object ID if vehicle is not yet registered in savegame
            local netId = (NetworkUtil and NetworkUtil.getObjectId and NetworkUtil.getObjectId(combine))
                       or (combine.rootVehicle and NetworkUtil and NetworkUtil.getObjectId and NetworkUtil.getObjectId(combine.rootVehicle))
                       or combine.id
            if netId and type(netId) == "number" and netId > 0 then
                machineKey = string.format("%s_net%d", baseKey, netId)
            else
                local idPart = tostring(combine.rootNode or "0")
                machineKey = string.format("%s#%s", baseKey, idPart)
            end
        end
    end

    if spec and not machineKey:find("#%d+$") and not machineKey:find("_net%d+$") then
        spec.machineId = machineKey
    end
    return machineKey
end

---EN: Returns the isolated trip odometer for a specific combine
---UA: Повертає ізольований одометр сесії для конкретного комбайна
function RHM_HarvestTracker:getCombineTrip(farmId, combine)
    if not combine then return nil end
    local farm = self:getFarmData(farmId or (combine.getOwnerFarmId and combine:getOwnerFarmId()) or 1)
    local machineKey = RHM_HarvestTracker.getMachineKey(combine)
    if farm and farm.combineTrips and farm.combineTrips[machineKey] then
        local mTrip = farm.combineTrips[machineKey]
        if combine.spec_rhm_Combine then
            combine.spec_rhm_Combine.trip = mTrip
        end
        return mTrip
    end
    if combine.spec_rhm_Combine and combine.spec_rhm_Combine.trip then
        return combine.spec_rhm_Combine.trip
    end
    return nil
end

---Creates a clean default data structure for a farm
function RHM_HarvestTracker:createDefaultFarmData()
    return {
        currentTrip = {
            fieldId = 0,
            cropName = "UNKNOWN",
            fillTypeIndex = FillType.UNKNOWN,
            harvestedLiters = 0,
            harvestedMassKg = 0,
            harvestedAreaHa = 0,
            lostLiters = 0,
            lossMoney = 0,
            fuelUsedL = 0,
            reasons = {
                speed = 0,
                settings = 0,
                moisture = 0,
                wear = 0,
                slope = 0
            },
            sessionDuration = 0,
            avgSpeedSum = 0,
            avgSpeedCount = 0,
            avgLoadSum = 0,
            avgLoadCount = 0,
            qualityImpSum = 0,
            qualityCrkSum = 0,
            qualityVolL = 0,
            qualityWetExSum = 0,
            efficiencyRank = RHM_HarvestTracker.RANK_A,
            isActive = false,
            lastMachineKey = nil
        },
        combineTrips = {},
        fleetStats = {},
        yearlyStats = {},
        seasonHistory = {},
        fieldHeatmaps = {},
        fieldClusters = {},
        fieldClusterMembers = {},
        scannedFields = {},
        farmSettings = {
            aiSpeedLimiter = true,
            aiMaxLossPct = 2.0,
            volunteerCrops = true,
            autoResetOnFieldChange = true,
            autoResetMode = 1
        }
    }
end

---Returns the farm data table for the given farmId, initializing if necessary
function RHM_HarvestTracker:getFarmData(farmId)
    local spectatorId = FarmManager and FarmManager.SPECTATOR_FARM_ID
    local isMP = (g_currentMission ~= nil and g_currentMission.missionDynamicInfo ~= nil and g_currentMission.missionDynamicInfo.isMultiplayer == true)
    if isMP and (farmId == 0 or (spectatorId ~= nil and farmId == spectatorId)) then
        if self._spectatorDummyFarm == nil then
            self._spectatorDummyFarm = self:createDefaultFarmData()
        end
        return self._spectatorDummyFarm
    end
    if farmId == nil or farmId == 0 or (spectatorId ~= nil and farmId == spectatorId) then
        farmId = 1
    end
    if not self.farms[farmId] then
        self.farms[farmId] = self:createDefaultFarmData()
    end
    return self.farms[farmId]
end

---Calculates efficiency scorecard grade from total loss percentage
function RHM_HarvestTracker.calculateEfficiencyRank(lossPct)
    if lossPct == nil then return RHM_HarvestTracker.RANK_A end
    if lossPct < RHM_HarvestTracker.THRESHOLD_RANK_A then
        return RHM_HarvestTracker.RANK_A
    elseif lossPct < RHM_HarvestTracker.THRESHOLD_RANK_B then
        return RHM_HarvestTracker.RANK_B
    elseif lossPct < RHM_HarvestTracker.THRESHOLD_RANK_C then
        return RHM_HarvestTracker.RANK_C
    else
        return RHM_HarvestTracker.RANK_D
    end
end

---Determines the dominant root cause of loss based on accumulated volumes
function RHM_HarvestTracker.getDominantLossFactor(reasons)
    if not reasons then return "speed" end
    local maxVal = reasons.speed or 0
    local dominant = "speed"

    if (reasons.settings or 0) > maxVal then
        maxVal = reasons.settings
        dominant = "settings"
    end
    if (reasons.moisture or 0) > maxVal then
        maxVal = reasons.moisture
        dominant = "moisture"
    end
    if (reasons.wear or 0) > maxVal then
        maxVal = reasons.wear
        dominant = "wear"
    end
    if (reasons.slope or 0) > maxVal then
        maxVal = reasons.slope
        dominant = "slope"
    end

    return dominant
end

---EN: Resolves the effective master field ID for any merged/clustered field
---UA: Повертає майстер-номер поля для будь-якого об'єднаного в кластер контуру
function RHM_HarvestTracker:getMasterFieldId(farmId, fieldId)
    if not fieldId or fieldId <= 0 then return fieldId or 0 end
    local farm = self:getFarmData(farmId or 1)
    if farm and farm.fieldClusterMembers and farm.fieldClusterMembers[fieldId] then
        local curr = farm.fieldClusterMembers[fieldId]
        local visited = { [fieldId] = true }
        while farm.fieldClusterMembers[curr] and farm.fieldClusterMembers[curr] ~= curr and not visited[curr] do
            visited[curr] = true
            curr = farm.fieldClusterMembers[curr]
        end
        return curr
    end
    return fieldId
end

---EN: Builds or returns cached farmland centers, bounding boxes, and geographic adjacency graph.
---UA: Будує або повертає кеш центрів, меж земельних ділянок та граф географічної суміжності.
function RHM_HarvestTracker:getFarmlandGraph()
    if self._farmlandGraph then
        return self._farmlandGraph
    end

    local graph = {
        centers = {},
        boxes = {},
        neighbors = {},
        borderPoints = {}
    }

    if not g_farmlandManager or not g_farmlandManager.getFarmlandIdAtWorldPosition then
        self._farmlandGraph = graph
        return graph
    end

    local mapSize = 4096
    if g_currentMission then
        if g_currentMission.terrainRootNode and g_currentMission.terrainRootNode ~= 0 and getTerrainSize then
            local tSize = getTerrainSize(g_currentMission.terrainRootNode)
            if tSize and tSize > 0 then
                mapSize = tSize
            end
        elseif g_currentMission.terrainSize and g_currentMission.terrainSize > 0 then
            mapSize = g_currentMission.terrainSize
        end
    end

    local halfSize = mapSize * 0.5
    local step = (mapSize > 4096) and 48 or 32

    local accum = {}
    local lastColFml = {}

    for z = -halfSize, halfSize, step do
        local lastRowFmlId = 0
        local lastRowFmlX = -halfSize - 999

        for x = -halfSize, halfSize, step do
            local fmlId = g_farmlandManager:getFarmlandIdAtWorldPosition(x, z) or 0

            if fmlId > 0 then
                local acc = accum[fmlId]
                if not acc then
                    acc = { sumX = 0, sumZ = 0, count = 0, minX = x, maxX = x, minZ = z, maxZ = z }
                    accum[fmlId] = acc
                else
                    acc.sumX = acc.sumX + x
                    acc.sumZ = acc.sumZ + z
                    acc.count = acc.count + 1
                    if x < acc.minX then acc.minX = x end
                    if x > acc.maxX then acc.maxX = x end
                    if z < acc.minZ then acc.minZ = z end
                    if z > acc.maxZ then acc.maxZ = z end
                end

                graph.neighbors[fmlId] = graph.neighbors[fmlId] or {}
                graph.borderPoints[fmlId] = graph.borderPoints[fmlId] or {}

                -- Horizontal contact across immediate adjacent grid cells
                if lastRowFmlId > 0 and lastRowFmlId ~= fmlId and (x - lastRowFmlX) <= (step + 4) then
                    graph.neighbors[fmlId][lastRowFmlId] = true
                    graph.neighbors[lastRowFmlId] = graph.neighbors[lastRowFmlId] or {}
                    graph.neighbors[lastRowFmlId][fmlId] = true

                    -- Binary bisection to find the authentic boundary coordinate (within 0.5m)
                    local xA, xB = lastRowFmlX, x
                    for _ = 1, 6 do
                        local mid = (xA + xB) * 0.5
                        local fMid = g_farmlandManager:getFarmlandIdAtWorldPosition(mid, z) or 0
                        if fMid == lastRowFmlId then
                            xA = mid
                        else
                            xB = mid
                        end
                    end
                    local bx = (xA + xB) * 0.5
                    local bz = z

                    graph.borderPoints[fmlId][lastRowFmlId] = graph.borderPoints[fmlId][lastRowFmlId] or {}
                    if #graph.borderPoints[fmlId][lastRowFmlId] < 8 then
                        table.insert(graph.borderPoints[fmlId][lastRowFmlId], { x = bx, z = bz })
                    end
                    graph.borderPoints[lastRowFmlId] = graph.borderPoints[lastRowFmlId] or {}
                    graph.borderPoints[lastRowFmlId][fmlId] = graph.borderPoints[lastRowFmlId][fmlId] or {}
                    if #graph.borderPoints[lastRowFmlId][fmlId] < 8 then
                        table.insert(graph.borderPoints[lastRowFmlId][fmlId], { x = bx, z = bz })
                    end
                end
                lastRowFmlId = fmlId
                lastRowFmlX = x

                -- Vertical contact across immediate adjacent grid cells
                local colData = lastColFml[x]
                if colData and colData.id > 0 and colData.id ~= fmlId and (z - colData.z) <= (step + 4) then
                    local northFml = colData.id
                    graph.neighbors[fmlId][northFml] = true
                    graph.neighbors[northFml] = graph.neighbors[northFml] or {}
                    graph.neighbors[northFml][fmlId] = true

                    -- Binary bisection to find the authentic boundary coordinate (within 0.5m)
                    local zA, zB = colData.z, z
                    for _ = 1, 6 do
                        local mid = (zA + zB) * 0.5
                        local fMid = g_farmlandManager:getFarmlandIdAtWorldPosition(x, mid) or 0
                        if fMid == northFml then
                            zA = mid
                        else
                            zB = mid
                        end
                    end
                    local bx = x
                    local bz = (zA + zB) * 0.5

                    graph.borderPoints[fmlId][northFml] = graph.borderPoints[fmlId][northFml] or {}
                    if #graph.borderPoints[fmlId][northFml] < 8 then
                        table.insert(graph.borderPoints[fmlId][northFml], { x = bx, z = bz })
                    end
                    graph.borderPoints[northFml] = graph.borderPoints[northFml] or {}
                    graph.borderPoints[northFml][fmlId] = graph.borderPoints[northFml][fmlId] or {}
                    if #graph.borderPoints[northFml][fmlId] < 8 then
                        table.insert(graph.borderPoints[northFml][fmlId], { x = bx, z = bz })
                    end
                end
                lastColFml[x] = { id = fmlId, z = z }
            end
        end
    end

    for fmlId, data in pairs(accum) do
        if data.count > 0 then
            graph.centers[fmlId] = {
                x = data.sumX / data.count,
                z = data.sumZ / data.count
            }
            graph.boxes[fmlId] = {
                minX = data.minX,
                maxX = data.maxX,
                minZ = data.minZ,
                maxZ = data.maxZ
            }
        end
    end

    self._farmlandGraph = graph
    return graph
end

---EN: Resolves 2D world center coordinates for any field or farmland parcel
---UA: Визначає 2D координати центру будь-якого поля чи земельної ділянки
function RHM_HarvestTracker:getFieldCenter(fieldId)
    if not fieldId or fieldId <= 0 then return nil, nil end
    if g_fieldManager and g_fieldManager.getFieldById then
        local f = g_fieldManager:getFieldById(fieldId)
        if f then
            if f.getCenterOfFieldWorldPosition then
                return f:getCenterOfFieldWorldPosition()
            elseif f.rootNode and f.rootNode ~= 0 and entityExists(f.rootNode) then
                local cx, _, cz = getWorldTranslation(f.rootNode)
                return cx, cz
            elseif f.fieldPositionX and f.fieldPositionZ then
                return f.fieldPositionX, f.fieldPositionZ
            elseif f.posX and f.posZ then
                return f.posX, f.posZ
            end
        end
    end
    local graph = self:getFarmlandGraph()
    if graph and graph.centers and graph.centers[fieldId] then
        return graph.centers[fieldId].x, graph.centers[fieldId].z
    end
    return nil, nil
end

---EN: Calculates horizontal distance between centers of two fields or farmland parcels
---UA: Обчислює горизонтальну відстань між центрами двох полів або земельних ділянок
function RHM_HarvestTracker:getFieldDistance(fieldIdA, fieldIdB)
    if not fieldIdA or not fieldIdB or fieldIdA <= 0 or fieldIdB <= 0 or fieldIdA == fieldIdB then
        return 0.0
    end
    local ax, az = self:getFieldCenter(fieldIdA)
    local bx, bz = self:getFieldCenter(fieldIdB)
    if ax and az and bx and bz then
        return MathUtil.vector2Length(ax - bx, az - bz)
    end
    return 999.0
end

---EN: Queries all owned authentic field IDs and farmland parcel IDs for a given farm.
---UA: Отримує всі номери власних зареєстрованих полів та земельних ділянок для заданої ферми.
function RHM_HarvestTracker:getOwnedFieldIds(farmId)
    local farm = self:getFarmData(farmId or 1)
    local ownedIds = {}
    local ownedFarmlands = {}
    if g_farmlandManager then
        if g_farmlandManager.getOwnedFarmlandIdsByFarmId then
            local ids = g_farmlandManager:getOwnedFarmlandIdsByFarmId(farmId or 1)
            if ids then
                for _, id in pairs(ids) do
                    if type(id) == "number" and id > 0 then
                        ownedFarmlands[id] = true
                        ownedIds[id] = true
                    end
                end
            end
        end
        if g_farmlandManager.farmlands then
            for fmlId, fml in pairs(g_farmlandManager.farmlands) do
                local owner = fml.ownerFarmId
                if (not owner or owner == 0) and g_farmlandManager.getFarmlandOwner then
                    owner = g_farmlandManager:getFarmlandOwner(fmlId)
                end
                if owner == (farmId or 1) then
                    ownedFarmlands[fmlId] = true
                    ownedIds[fmlId] = true
                end
            end
        end
    end

    if g_fieldManager then
        local fieldList = nil
        if g_fieldManager.getFields then
            fieldList = g_fieldManager:getFields()
        end
        if not fieldList or (type(fieldList) == "table" and next(fieldList) == nil) then
            fieldList = g_fieldManager.fields or g_fieldManager.fieldList or g_fieldManager.idToField
        end
        if fieldList then
            for _, field in pairs(fieldList) do
                local fid = (field.getId and field:getId()) or field.fieldId or field.id
                if fid and fid > 0 then
                    local fFarmland = (field.getFarmland and field:getFarmland()) or field.farmland
                    local fmlId = (fFarmland and ((fFarmland.getId and fFarmland:getId()) or fFarmland.id))
                               or field.farmlandId or (field.farmland and (field.farmland.id or field.farmland.farmlandId))
                    if (not fmlId or fmlId == 0) and g_farmlandManager and g_farmlandManager.getFarmlandIdAtWorldPosition then
                        if field.rootNode and field.rootNode ~= 0 and entityExists(field.rootNode) then
                            local wx, _, wz = getWorldTranslation(field.rootNode)
                            fmlId = g_farmlandManager:getFarmlandIdAtWorldPosition(wx, wz) or 0
                        elseif field.fieldPositionX and field.fieldPositionZ then
                            fmlId = g_farmlandManager:getFarmlandIdAtWorldPosition(field.fieldPositionX, field.fieldPositionZ) or 0
                        end
                    end
                    if fmlId and fmlId > 0 and ownedFarmlands[fmlId] then
                        ownedIds[fid] = true
                    end
                end
            end
        end
    end

    for fmlId, _ in pairs(ownedFarmlands) do
        ownedIds[fmlId] = true
    end

    return ownedIds
end

---EN: Resolves authentic cadastral farmland parcel ID for any Field object using coordinates and engine fallbacks.
---UA: Визначає автентичний кадастровий номер ділянки (farmland ID) для об'єкта поля через координати.
---@param field table|nil Field object from g_fieldManager
---@return number farmlandId
function RHM_HarvestTracker.resolveFarmlandId(field)
    if not field then return 0 end
    if field.farmlandId and type(field.farmlandId) == "number" and field.farmlandId > 0 then
        return field.farmlandId
    end
    local fl = (field.getFarmland and field:getFarmland()) or field.farmland
    if fl then
        local flid = (fl.getId and fl:getId()) or fl.id or fl.farmlandId
        if flid and type(flid) == "number" and flid > 0 then
            return flid
        end
    end
    if g_farmlandManager and g_farmlandManager.getFarmlandIdAtWorldPosition then
        if field.rootNode and field.rootNode ~= 0 and entityExists(field.rootNode) then
            local wx, _, wz = getWorldTranslation(field.rootNode)
            local fid = g_farmlandManager:getFarmlandIdAtWorldPosition(wx, wz)
            if fid and fid > 0 then return fid end
        end
        if field.fieldPositionX and field.fieldPositionZ then
            local fid = g_farmlandManager:getFarmlandIdAtWorldPosition(field.fieldPositionX, field.fieldPositionZ)
            if fid and fid > 0 then return fid end
        end
        if field.posX and field.posZ then
            local fid = g_farmlandManager:getFarmlandIdAtWorldPosition(field.posX, field.posZ)
            if fid and fid > 0 then return fid end
        end
        if field.node and field.node ~= 0 and entityExists(field.node) then
            local wx, _, wz = getWorldTranslation(field.node)
            local fid = g_farmlandManager:getFarmlandIdAtWorldPosition(wx, wz)
            if fid and fid > 0 then return fid end
        end
        if field.mapMarker and field.mapMarker ~= 0 and entityExists(field.mapMarker) then
            local wx, _, wz = getWorldTranslation(field.mapMarker)
            local fid = g_farmlandManager:getFarmlandIdAtWorldPosition(wx, wz)
            if fid and fid > 0 then return fid end
        end
    end
    return 0
end

---EN: Applies completed RHM_FieldScanner component topology & crop areas to farm data.
---UA: Застосовує результати сканування реальної геометрії та площ культур до даних ферми.
function RHM_HarvestTracker:applyScannedFieldComponent(farmId, comp)
    if not g_currentMission or not g_currentMission:getIsServer() then return end
    if not comp or not comp.masterFieldId or comp.masterFieldId == 0 then return end

    local farm = self:getFarmData(farmId or 1)
    farm.scannedFields = farm.scannedFields or {}
    farm.fieldClusters = farm.fieldClusters or {}
    farm.fieldClusterMembers = farm.fieldClusterMembers or {}

    local masterId = comp.masterFieldId
    local membersCopy = {}
    local memberSet = {}
    for _, mId in ipairs(comp.memberFieldIds or {}) do
        if mId > 0 then
            table.insert(membersCopy, mId)
            memberSet[mId] = true
        end
    end

    -- Reconcile authoritative cluster membership for positive map field IDs
    -- Prefer any existing cluster master, active trip field, or field with saved harvest progress
    if #membersCopy > 1 and masterId > 0 then
        local targetMaster = nil
        for _, mId in ipairs(membersCopy) do
            if farm.fieldClusters[mId] ~= nil then
                targetMaster = mId
                break
            end
        end
        if targetMaster == nil and farm.currentTrip and (farm.currentTrip.fieldId or 0) > 0 and memberSet[farm.currentTrip.fieldId] then
            targetMaster = farm.currentTrip.fieldId
        end
        if targetMaster == nil and farm.combineTrips then
            for _, mTrip in pairs(farm.combineTrips) do
                if (mTrip.fieldId or 0) > 0 and memberSet[mTrip.fieldId] and ((mTrip.harvestedLiters or 0) > 0 or (mTrip.harvestedAreaHa or 0) > 0) then
                    targetMaster = mTrip.fieldId
                    break
                end
            end
        end
        if targetMaster == nil and farm.fieldStats then
            local bestLiters = 0
            for _, mId in ipairs(membersCopy) do
                local fs = farm.fieldStats[mId]
                if fs and (fs.harvestedLiters or 0) > bestLiters then
                    bestLiters = fs.harvestedLiters or 0
                    targetMaster = mId
                end
            end
        end
        targetMaster = targetMaster or membersCopy[1]
        masterId = targetMaster
        for _, mId in ipairs(membersCopy) do
            if mId ~= targetMaster then
                self:clusterFields(farmId, targetMaster, mId)
                if farm.currentTrip and farm.currentTrip.fieldId == mId then
                    farm.currentTrip.fieldId = targetMaster
                end
                if farm.combineTrips then
                    for _, mTrip in pairs(farm.combineTrips) do
                        if mTrip.fieldId == mId then
                            mTrip.fieldId = targetMaster
                        end
                    end
                end
            end
        end
        if farm.fieldClusters[targetMaster] then
            farm.fieldClusters[targetMaster].realAreaHa = comp.realAreaHa or 0
            -- Prune any previously false-merged members that BFS proved disconnected
            local toRemove = {}
            for oldMem, _ in pairs(farm.fieldClusters[targetMaster].members or {}) do
                if oldMem ~= targetMaster and not memberSet[oldMem] then
                    table.insert(toRemove, oldMem)
                end
            end
            for _, remId in ipairs(toRemove) do
                self:unclusterField(farmId, remId)
            end
        end
    elseif #membersCopy == 1 and masterId > 0 then
        local existingMaster = self:getMasterFieldId(farmId, masterId)
        if existingMaster ~= masterId then
            self:unclusterField(farmId, masterId)
        elseif farm.fieldClusters[masterId] then
            local toRemove = {}
            for oldMem, _ in pairs(farm.fieldClusters[masterId].members or {}) do
                if oldMem ~= masterId then
                    table.insert(toRemove, oldMem)
                end
            end
            for _, remId in ipairs(toRemove) do
                self:unclusterField(farmId, remId)
            end
        end
    end

    -- Evict stale scanned entries that belonged to any member of this component under another master
    for oldKey, oldEntry in pairs(farm.scannedFields) do
        if oldKey ~= masterId and oldEntry.memberFieldIds then
            for _, mId in ipairs(oldEntry.memberFieldIds) do
                if memberSet[mId] then
                    farm.scannedFields[oldKey] = nil
                    break
                end
            end
        end
    end

    local cropsCopy = {}
    for cKey, cInfo in pairs(comp.crops or {}) do
        cropsCopy[cKey] = {
            cropName = cInfo.cropName or cKey,
            title = cInfo.title or cInfo.cropName or cKey,
            totalAreaHa = cInfo.totalAreaHa or 0,
            remainingHa = cInfo.harvestableAreaHa or 0,
            cutAreaHa = cInfo.cutAreaHa or 0,
            stateKey = cInfo.stateKey or "growing"
        }
    end

    local env = g_currentMission and g_currentMission.environment
    farm.scannedFields[masterId] = {
        masterFieldId = masterId,
        memberFieldIds = membersCopy,
        realAreaHa = comp.realAreaHa or 0,
        baseXmlAreaHa = comp.baseXmlAreaHa or 0,
        isContract = comp.isContract == true,
        isCustom = comp.isCustom == true,
        customIndex = comp.customIndex or 0,
        lastScannedMs = comp.lastScannedMs or (g_time or 0),
        scannedYear = comp.scannedYear or (env and env.currentYear) or 1,
        scannedDay = comp.scannedDay or (env and env.currentDay) or 1,
        scannedPeriod = comp.scannedPeriod or (env and env.currentPeriod) or 1,
        crops = cropsCopy
    }

    local pending = self:getPendingFarmSync(farmId or 1)
    pending.fieldClusters = farm.fieldClusters
    pending.scannedFields = farm.scannedFields
    if farm.combineTrips then pending.combineTrips = farm.combineTrips end
    pending.currentTrip = farm.currentTrip
end

---EN: Returns the combined harvested area (ha) across all combines and saved field stats for a field/crop.
---    Prevents single-combine trip odometers from under-reporting % completion on multi-combine fields or after reload.
---UA: Повертає сумарну зібрану площу (га) по всіх комбайнах і збереженій статистиці поля для точного % прогресу.
function RHM_HarvestTracker:getFieldCombinedHarvestedAreaHa(farmId, fieldId, cropName, fallbackAreaHa)
    local fId = farmId or 1
    local bestHa = fallbackAreaHa or 0
    local masterId = (fieldId ~= nil and fieldId > 0) and self:getMasterFieldId(fId, fieldId) or (fieldId or 0)
    if masterId == 0 then
        return bestHa
    end
    local farm = self:getFarmData(fId)
    if not farm then
        return bestHa
    end

    local wantStraw = RHM_HarvestTracker.isStrawCropName(cropName)
    local wantCropUpper = nil
    if cropName and cropName ~= "" and cropName ~= "--" and cropName ~= "UNKNOWN" then
        wantCropUpper = string.upper(tostring(cropName))
    end

    if farm.combineTrips then
        local sumCombineHa = 0
        for _, mTrip in pairs(farm.combineTrips) do
            if mTrip and (mTrip.harvestedAreaHa or 0) > 0 then
                local rawFid = mTrip.masterFieldId or mTrip.fieldId or 0
                local mMaster = (rawFid > 0) and self:getMasterFieldId(fId, rawFid) or rawFid
                if mMaster == masterId and RHM_HarvestTracker.isStrawCropName(mTrip.cropName) == wantStraw then
                    local matchesCrop = true
                    if (not wantStraw) and wantCropUpper ~= nil and mTrip.cropName and mTrip.cropName ~= "" and mTrip.cropName ~= "--" and mTrip.cropName ~= "UNKNOWN" then
                        matchesCrop = (string.upper(tostring(mTrip.cropName)) == wantCropUpper)
                    end
                    if matchesCrop then
                        sumCombineHa = sumCombineHa + (mTrip.harvestedAreaHa or 0)
                    end
                end
            end
        end
        if sumCombineHa > bestHa then
            bestHa = sumCombineHa
        end
    end

    if farm.fieldStats then
        local fsAreaSum = 0
        local function addFsArea(fs)
            if not fs then return end
            if wantStraw then
                if fs.strawStats and (fs.strawStats.harvestedAreaHa or 0) > 0 then
                    fsAreaSum = fsAreaSum + (fs.strawStats.harvestedAreaHa or 0)
                end
            elseif (fs.harvestedAreaHa or 0) > 0 then
                local fsCrop = fs.lastCropName or fs.lastCrop
                local matchesCrop = true
                if wantCropUpper ~= nil and fsCrop and fsCrop ~= "" and fsCrop ~= "--" and fsCrop ~= "UNKNOWN" then
                    matchesCrop = (string.upper(tostring(fsCrop)) == wantCropUpper)
                end
                if matchesCrop then
                    fsAreaSum = fsAreaSum + (fs.harvestedAreaHa or 0)
                end
            end
        end

        local cluster = (masterId > 0 and farm.fieldClusters and farm.fieldClusters[masterId]) or nil
        if cluster and cluster.members then
            for cId, _ in pairs(cluster.members) do
                addFsArea(farm.fieldStats[cId])
            end
        else
            addFsArea(farm.fieldStats[masterId])
        end
        if fsAreaSum > bestHa then
            bestHa = fsAreaSum
        end
    end

    return bestHa
end

---EN: Resolves the effective area & live harvest progress (%) for a field and optional crop, reconciling against live terrain state.
---UA: Визначає реальну площу поля, площу культури та точний % збору врожаю із звіркою за фактичним станом посівів на землі.
function RHM_HarvestTracker:getFieldHarvestProgress(farmId, fieldId, cropName, harvestedAreaHa)
    local fId = farmId or 1
    local harvHa = harvestedAreaHa or 0
    local masterId = (fieldId ~= nil and fieldId > 0) and self:getMasterFieldId(fId, fieldId) or (fieldId or 0)
    local farm = self:getFarmData(fId)
    local serverScanned = (masterId ~= 0 and farm and farm.scannedFields and farm.scannedFields[masterId]) or nil
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    local clientComp = (masterId ~= 0 and scanner and scanner.getClientComponentByFieldId) and scanner:getClientComponentByFieldId(fId, masterId) or nil

    local env = g_currentMission and g_currentMission.environment
    local curYear = (env and env.currentYear) or 1
    local curDay = (env and env.currentDay) or 1
    local curPeriod = (env and env.currentPeriod) or 1
    local isServerFresh = serverScanned ~= nil
        and ((serverScanned.lastScannedMs or 0) > 0)
        and ((serverScanned.scannedYear or curYear) == curYear)
        and ((serverScanned.scannedDay or curDay) == curDay)
        and ((serverScanned.scannedPeriod or curPeriod) == curPeriod)

    local realFieldAreaHa = 0
    if isServerFresh and (serverScanned.realAreaHa or 0) > 0.01 then
        realFieldAreaHa = serverScanned.realAreaHa
    elseif clientComp and (clientComp.realAreaHa or 0) > 0.01 then
        realFieldAreaHa = clientComp.realAreaHa
    elseif serverScanned and (serverScanned.realAreaHa or 0) > 0.01 then
        realFieldAreaHa = serverScanned.realAreaHa
    elseif masterId > 0 then
        realFieldAreaHa = RHM_HarvestTracker.getFieldNominalAreaHa(masterId, nil, nil, fId)
    end

    local cropKey = nil
    if cropName and cropName ~= "" and cropName ~= "--" and cropName ~= "UNKNOWN" then
        cropKey = string.upper(tostring(cropName))
    end

    local cropInfo = nil
    local fromServer = false
    if cropKey ~= nil then
        if isServerFresh and serverScanned.crops and serverScanned.crops[cropKey] then
            cropInfo = serverScanned.crops[cropKey]
            fromServer = true
        elseif clientComp and clientComp.crops and clientComp.crops[cropKey] then
            cropInfo = clientComp.crops[cropKey]
        elseif serverScanned and serverScanned.crops and serverScanned.crops[cropKey] then
            cropInfo = serverScanned.crops[cropKey]
            fromServer = true
        end
    end

    local isLiveScan = isServerFresh or (clientComp ~= nil)
    if not isLiveScan and serverScanned ~= nil and (not self._lastLoadWasRollback) then
        if serverScanned.scannedYear == curYear and serverScanned.scannedDay == curDay and serverScanned.scannedPeriod == curPeriod then
            isLiveScan = true
        end
    end

    if cropInfo ~= nil then
        local remHa = fromServer and (cropInfo.remainingHa or 0) or (cropInfo.harvestableAreaHa or cropInfo.remainingHa or 0)
        local cutHa = cropInfo.cutAreaHa or 0
        local totHa = cropInfo.totalAreaHa or 0

        -- When live terrain clearly exhibits harvested stubble alongside remaining standing crop,
        -- ground-truth physical area (cut / (cut + remaining)) matches the in-game map directly.
        if isLiveScan and cutHa >= 0.02 and (cutHa + remHa) > 0.05 and cropInfo.stateKey ~= "growing" then
            if remHa <= 0.02 then
                local effCropHa = math.max(totHa, cutHa, harvHa)
                if realFieldAreaHa > 0.01 and effCropHa > realFieldAreaHa then
                    effCropHa = realFieldAreaHa
                end
                return 100.0, effCropHa, 0.0, realFieldAreaHa, true
            else
                local physTotal = cutHa + remHa
        local effCropHa = math.max(totHa, physTotal, harvHa)
        if realFieldAreaHa > 0.01 and effCropHa > realFieldAreaHa then
            effCropHa = realFieldAreaHa
        end
        local pct = math.min(100.0, (cutHa / math.max(0.01, physTotal)) * 100.0)
        return pct, effCropHa, remHa, realFieldAreaHa, true
            end
        end

        -- Physical terrain sanity cap: protect against stale stats after crash/rollback or replanting
        local effectiveHarv = harvHa
        if isLiveScan and realFieldAreaHa > 0.1 and harvHa >= 0.04 then
            if remHa >= (realFieldAreaHa * 0.97) and cutHa < 0.05 and harvHa >= 0.25 then
                effectiveHarv = 0.0
            elseif remHa > 0.1 then
                local maxPhysicallyCutHa = math.max(0.0, realFieldAreaHa - remHa)
                if harvHa > (maxPhysicallyCutHa * 1.25 + 0.5) then
                    effectiveHarv = maxPhysicallyCutHa
                end
            end
        end

        if effectiveHarv >= 0.04 and remHa <= 0.02 and cropInfo.stateKey ~= "growing" then
            local effCropHa = math.max(totHa, effectiveHarv)
            if realFieldAreaHa > 0.01 and effCropHa > realFieldAreaHa then
                effCropHa = realFieldAreaHa
            end
            return 100.0, effCropHa, 0.0, realFieldAreaHa, true
        end

        local denom = effectiveHarv + remHa
        local effCropHa = math.max(totHa, denom)
        if realFieldAreaHa > 0.01 and effCropHa > realFieldAreaHa and remHa <= 0.05 then
            effCropHa = realFieldAreaHa
        end
        local pct = (denom > 0.001) and math.min(100.0, (effectiveHarv / denom) * 100.0) or 0.0
        return pct, effCropHa, remHa, realFieldAreaHa, true
    end

    local pct = (realFieldAreaHa > 0.001) and math.min(100.0, (harvHa / realFieldAreaHa) * 100.0) or 0.0
    local remFallback = math.max(0.0, realFieldAreaHa - harvHa)
    return pct, realFieldAreaHa, remFallback, realFieldAreaHa, (serverScanned ~= nil or clientComp ~= nil)
end

---EN: Evaluates whether two fields are physically connected / plowed together on the terrain.
---UA: Перевіряє, чи два поля фізично з'єднані (розорані разом) на карті.
function RHM_HarvestTracker:areFieldsPhysicallyConnected(farmId, fieldIdA, fieldIdB, ignoreCluster)
    if not fieldIdA or not fieldIdB or fieldIdA <= 0 or fieldIdB <= 0 or fieldIdA == fieldIdB then
        return false
    end

    local farm = self:getFarmData(farmId or 1)
    if not farm then return false end

    -- Fast-path when cluster membership is trusted
    if not ignoreCluster and farm.fieldClusterMembers and farm.fieldClusterMembers[fieldIdA] and farm.fieldClusterMembers[fieldIdB] then
        if farm.fieldClusterMembers[fieldIdA] == farm.fieldClusterMembers[fieldIdB] then
            return true
        end
    end

    -- Authoritative ground-truth check via RHM_FieldScanner connected-component BFS
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner ~= nil then
        local compA = (scanner.getServerComponentByFieldId and scanner:getServerComponentByFieldId(farmId, fieldIdA))
                   or (scanner.getClientComponentByFieldId and scanner:getClientComponentByFieldId(farmId, fieldIdA))
        local compB = (scanner.getServerComponentByFieldId and scanner:getServerComponentByFieldId(farmId, fieldIdB))
                   or (scanner.getClientComponentByFieldId and scanner:getClientComponentByFieldId(farmId, fieldIdB))
        if compA ~= nil and compB ~= nil then
            return compA.id == compB.id
        end
        if compA ~= nil and compB == nil then
            -- Full BFS starting from fieldIdA reached all physically bridged farmlands and did not touch fieldIdB
            return false
        end
        if compB ~= nil and compA == nil then
            return false
        end
    end

    -- Check previously synced scannedFields clusters
    if farm.scannedFields then
        for _, sf in pairs(farm.scannedFields) do
            if sf.memberFieldIds and #sf.memberFieldIds > 1 then
                local hasA, hasB = false, false
                for _, mId in ipairs(sf.memberFieldIds) do
                    if mId == fieldIdA then hasA = true end
                    if mId == fieldIdB then hasB = true end
                end
                if hasA and hasB then
                    return true
                elseif hasA or hasB then
                    return false
                end
            end
        end
    end

    return false
end

---EN: Discovers all connected/merged fields via transitive Breadth-First Search (BFS) graph traversal.
---UA: Проактивно виявляє всі зв'язані/об'єднані поля за допомогою транзитивного хвильового пошуку (BFS).
function RHM_HarvestTracker:discoverAndClusterMergedFields(farmId, startFieldId, combine)
    if not g_currentMission:getIsServer() then return end
    if not startFieldId or startFieldId <= 0 then return end
    local farm = self:getFarmData(farmId or 1)
    if not farm then return end

    local existingMaster = self:getMasterFieldId(farmId, startFieldId)
    local ownedIds = self:getOwnedFieldIds(farmId)
    ownedIds[startFieldId] = true

    -- Transitive BFS traversal across owned fields starting strictly from seed field
    local queue = { startFieldId }
    local visited = { [startFieldId] = true }
    local clusterGroup = { [startFieldId] = true }

    while #queue > 0 do
        local currentField = table.remove(queue, 1)
        for candId, _ in pairs(ownedIds) do
            if not visited[candId] then
                if self:areFieldsPhysicallyConnected(farmId, currentField, candId, true) then
                    visited[candId] = true
                    clusterGroup[candId] = true
                    table.insert(queue, candId)
                end
            end
        end
    end

    -- Re-verify existing cluster members: prune any invalid/separated fields
    if existingMaster and farm.fieldClusters and farm.fieldClusters[existingMaster] then
        for oldMId, _ in pairs(farm.fieldClusters[existingMaster].members or {}) do
            if oldMId == existingMaster or self:areFieldsPhysicallyConnected(farmId, existingMaster, oldMId, true) then
                clusterGroup[oldMId] = true
            else
                self:unclusterField(farmId, oldMId)
            end
        end
    end

    local count = 0
    local sortedMembers = {}
    for mId, _ in pairs(clusterGroup) do
        count = count + 1
        table.insert(sortedMembers, mId)
    end
    table.sort(sortedMembers)

    local masterId = existingMaster or startFieldId or sortedMembers[1]

    if count > 1 then
        for _, mId in ipairs(sortedMembers) do
            if mId ~= masterId then
                self:clusterFields(farmId, masterId, mId)
            end
        end

        local memberStr = table.concat(sortedMembers, ", ")
        rhm_log(string.format("[RHM_HarvestTracker] Transitive Field Cluster active: Master Field %d (Members: [%s])", masterId, memberStr))
    end
end

---EN: Clusters a member field under a master field, merging existing stats and clusters
---UA: Об'єднує підпорядковане поле з майстер-полем у єдиний кластер
function RHM_HarvestTracker:clusterFields(farmId, masterId, memberId)
    if not g_currentMission:getIsServer() then return end
    if not masterId or not memberId or masterId <= 0 or memberId <= 0 or masterId == memberId then return end
    local farm = self:getFarmData(farmId or 1)
    farm.fieldClusters = farm.fieldClusters or {}
    farm.fieldClusterMembers = farm.fieldClusterMembers or {}

    local targetMaster = farm.fieldClusterMembers[masterId] or masterId
    local memberExistingMaster = farm.fieldClusterMembers[memberId]

    farm.fieldClusters[targetMaster] = farm.fieldClusters[targetMaster] or { members = { [targetMaster] = true } }
    farm.fieldClusters[targetMaster].members[targetMaster] = true
    farm.fieldClusters[targetMaster].members[memberId] = true
    farm.fieldClusterMembers[memberId] = targetMaster

    if memberExistingMaster and memberExistingMaster ~= targetMaster and farm.fieldClusters[memberExistingMaster] then
        for childId, _ in pairs(farm.fieldClusters[memberExistingMaster].members) do
            farm.fieldClusters[targetMaster].members[childId] = true
            farm.fieldClusterMembers[childId] = targetMaster
        end
        farm.fieldClusters[memberExistingMaster] = nil
    end

    -- Merge member fieldStats into master fieldStats
    if farm.fieldStats and farm.fieldStats[memberId] then
        local mStat = farm.fieldStats[memberId]
        local tStat = farm.fieldStats[targetMaster]
        if not tStat then
            farm.fieldStats[targetMaster] = mStat
            tStat = mStat
            tStat.fieldId = targetMaster
        else
            tStat.harvestedLiters = (tStat.harvestedLiters or 0) + (mStat.harvestedLiters or 0)
            tStat.harvestedMassKg = (tStat.harvestedMassKg or 0) + (mStat.harvestedMassKg or 0)
            tStat.harvestedAreaHa = (tStat.harvestedAreaHa or 0) + (mStat.harvestedAreaHa or 0)
            tStat.sessionDuration = (tStat.sessionDuration or 0) + (mStat.sessionDuration or 0)
            if mStat._lastDurationTimeMs ~= nil then
                tStat._lastDurationTimeMs = math.max(tStat._lastDurationTimeMs or 0, mStat._lastDurationTimeMs)
            end
            tStat.lostLiters = (tStat.lostLiters or 0) + (mStat.lostLiters or 0)
            tStat.lossMoney = (tStat.lossMoney or 0) + (mStat.lossMoney or 0)
            tStat.fuelUsedL = (tStat.fuelUsedL or 0) + (mStat.fuelUsedL or 0)
            tStat.operationsCount = math.max(tStat.operationsCount or 0, mStat.operationsCount or 0)
            if mStat.reasons then
                tStat.reasons = tStat.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                for rK, rV in pairs(mStat.reasons) do
                    tStat.reasons[rK] = (tStat.reasons[rK] or 0) + rV
                end
            end
            if mStat.cropVolumes then
                tStat.cropVolumes = tStat.cropVolumes or {}
                for cK, cV in pairs(mStat.cropVolumes) do
                    tStat.cropVolumes[cK] = (tStat.cropVolumes[cK] or 0) + cV
                end
            end
            if mStat.strawStats then
                tStat.strawStats = tStat.strawStats or {
                    harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
                    lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0, operationsCount = 0
                }
                local ts = tStat.strawStats
                local ms = mStat.strawStats
                ts.harvestedLiters = (ts.harvestedLiters or 0) + (ms.harvestedLiters or 0)
                ts.harvestedMassKg = (ts.harvestedMassKg or 0) + (ms.harvestedMassKg or 0)
                ts.harvestedAreaHa = (ts.harvestedAreaHa or 0) + (ms.harvestedAreaHa or 0)
                ts.lostLiters = (ts.lostLiters or 0) + (ms.lostLiters or 0)
                ts.lossMoney = (ts.lossMoney or 0) + (ms.lossMoney or 0)
                ts.fuelUsedL = (ts.fuelUsedL or 0) + (ms.fuelUsedL or 0)
                ts.sessionDuration = (ts.sessionDuration or 0) + (ms.sessionDuration or 0)
                ts.operationsCount = math.max(ts.operationsCount or 0, ms.operationsCount or 0)
                if ms._lastDurationTimeMs ~= nil then
                    ts._lastDurationTimeMs = math.max(ts._lastDurationTimeMs or 0, ms._lastDurationTimeMs)
                end
            end
        end
        farm.fieldStats[memberId] = nil
    end

    local pending = self:getPendingFarmSync(farmId or 1)
    pending.fieldClusters = farm.fieldClusters
    pending.fieldStats = farm.fieldStats or {}
    pending.replaceFieldStats = true
end

---EN: Removes a member field from its cluster
---UA: Вилучає поле з кластера
function RHM_HarvestTracker:unclusterField(farmId, memberId)
    if not g_currentMission:getIsServer() then return end
    if not memberId or memberId <= 0 then return end
    local farm = self:getFarmData(farmId or 1)
    if not farm or not farm.fieldClusterMembers then return end
    local masterId = farm.fieldClusterMembers[memberId]
    if masterId and farm.fieldClusters and farm.fieldClusters[masterId] then
        farm.fieldClusters[masterId].members[memberId] = nil
        local hasOther = false
        for cId, _ in pairs(farm.fieldClusters[masterId].members) do
            if cId ~= masterId then hasOther = true break end
        end
        if not hasOther then
            farm.fieldClusters[masterId] = nil
        end
    end
    farm.fieldClusterMembers[memberId] = nil
    local pending = self:getPendingFarmSync(farmId or 1)
    pending.fieldClusters = farm.fieldClusters
    pending.fieldStats = farm.fieldStats or {}
    pending.replaceFieldStats = true
end

---EN: Returns sorted list of all member fields in a cluster
---UA: Повертає відсортований список усіх номерів полів у кластері
function RHM_HarvestTracker:getClusterMembers(farmId, masterId)
    local farm = self:getFarmData(farmId or 1)
    if not farm or not masterId or masterId <= 0 then return { masterId or 0 } end
    local trueMaster = (farm.fieldClusterMembers and farm.fieldClusterMembers[masterId]) or masterId
    if not farm.fieldClusters or not farm.fieldClusters[trueMaster] then
        return { masterId }
    end
    local list = {}
    for cId, _ in pairs(farm.fieldClusters[trueMaster].members) do
        table.insert(list, cId)
    end
    table.sort(list)
    return list
end

local NON_CROP_UTILITY_NAMES = {
    DIESEL = true,
    DEF = true,
    WATER = true,
    AIR = true,
    SILAGE_ADDITIVE = true,
    METHANE = true,
    ELECTRICCHARGE = true,
    GREASE = true,
}

---@param name string|nil
---@return boolean
function RHM_HarvestTracker.isNonCropUtilityName(name)
    if type(name) ~= "string" or name == "" then
        return false
    end
    return NON_CROP_UTILITY_NAMES[string.upper(name)] == true
end

---@param liters number|nil
---@param massKg number|nil
---@param cropName string|nil
---@return number
function RHM_HarvestTracker.sanitizeStrawMassKg(liters, massKg, cropName)
    local l = tonumber(liters) or 0
    local m = tonumber(massKg) or 0
    if l > 0 and (m <= 0 or (m / l) > 0.25) then
        local dKgPerL = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityKgPerLiter
            and RHM_UnitConverter.getCropDensityKgPerLiter(cropName or "STRAW")) or 0.06
        if dKgPerL > 0.25 then
            dKgPerL = 0.06
        end
        return l * dKgPerL
    end
    return m
end

---@param cropName string|nil
---@return boolean isStraw
function RHM_HarvestTracker.isStrawCropName(cropName)
    if not cropName or cropName == "--" or cropName == "UNKNOWN" then
        return false
    end
    local u = string.upper(tostring(cropName))
    return u == "STRAW" or u == "STRAW_WINDROW" or (string.find(u, "STRAW", 1, true) ~= nil)
end

local function insertOrMergeSeasonHistory(farm, record)
    farm.seasonHistory = farm.seasonHistory or {}
    local isUnnamed = (record.machineName == nil or record.machineName == "")
    if isUnnamed then
        local cUp = string.upper(tostring(record.cropName or ""))
        for _, existing in ipairs(farm.seasonHistory) do
            local exUnnamed = (existing.machineName == nil or existing.machineName == "")
            if exUnnamed and existing.year == record.year and existing.fieldId == record.fieldId
               and string.upper(tostring(existing.cropName or "")) == cUp
               and (existing.isContract == true) == (record.isContract == true) then
                existing.harvested = (existing.harvested or 0) + (record.harvested or 0)
                existing.harvestedMassKg = (existing.harvestedMassKg or 0) + (record.harvestedMassKg or 0)
                existing.lost = (existing.lost or 0) + (record.lost or 0)
                existing.lossMoney = (existing.lossMoney or 0) + (record.lossMoney or 0)
                existing.fuelUsed = (existing.fuelUsed or 0) + (record.fuelUsed or 0)
                existing.areaHa = (existing.areaHa or 0) + (record.areaHa or 0)
                existing.sessionDuration = (existing.sessionDuration or 0) + (record.sessionDuration or 0)
                existing.qualityImpSum = (existing.qualityImpSum or 0) + (record.qualityImpSum or 0)
                existing.qualityCrkSum = (existing.qualityCrkSum or 0) + (record.qualityCrkSum or 0)
                existing.qualityVolL = (existing.qualityVolL or 0) + (record.qualityVolL or 0)
                existing.qualityWetExSum = (existing.qualityWetExSum or 0) + (record.qualityWetExSum or 0)
                local bio = (existing.harvested or 0) + (existing.lost or 0)
                local lPct = (bio > 0) and (((existing.lost or 0) / bio) * 100.0) or 0
                existing.efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(lPct)
                return
            end
        end
    end
    table.insert(farm.seasonHistory, 1, record)
    if #farm.seasonHistory > 50 then
        table.remove(farm.seasonHistory)
    end
end

function RHM_HarvestTracker.compactUnnamedSeasonHistory(history)
    if not history or #history <= 1 then
        return history
    end
    local mergedUnnamed = {}
    local compacted = {}
    for _, rec in ipairs(history) do
        local isUnnamed = (rec.machineName == nil or rec.machineName == "")
        if not isUnnamed then
            table.insert(compacted, rec)
        else
            local cUp = string.upper(tostring(rec.cropName or "UNKNOWN"))
            local key = string.format("%d_%d_%s_%s", rec.year or 1, rec.fieldId or 0, cUp, (rec.isContract == true) and "1" or "0")
            local ex = mergedUnnamed[key]
            if not ex then
                mergedUnnamed[key] = rec
                table.insert(compacted, rec)
            else
                ex.harvested = (ex.harvested or 0) + (rec.harvested or 0)
                ex.harvestedMassKg = (ex.harvestedMassKg or 0) + (rec.harvestedMassKg or 0)
                ex.lost = (ex.lost or 0) + (rec.lost or 0)
                ex.lossMoney = (ex.lossMoney or 0) + (rec.lossMoney or 0)
                ex.fuelUsed = (ex.fuelUsed or 0) + (rec.fuelUsed or 0)
                ex.areaHa = (ex.areaHa or 0) + (rec.areaHa or 0)
                ex.sessionDuration = (ex.sessionDuration or 0) + (rec.sessionDuration or 0)
                ex.qualityImpSum = (ex.qualityImpSum or 0) + (rec.qualityImpSum or 0)
                ex.qualityCrkSum = (ex.qualityCrkSum or 0) + (rec.qualityCrkSum or 0)
                ex.qualityVolL = (ex.qualityVolL or 0) + (rec.qualityVolL or 0)
                ex.qualityWetExSum = (ex.qualityWetExSum or 0) + (rec.qualityWetExSum or 0)
                local bio = (ex.harvested or 0) + (ex.lost or 0)
                local lPct = (bio > 0) and (((ex.lost or 0) / bio) * 100.0) or 0
                ex.efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(lPct)
            end
        end
    end
    while #history > 0 do
        table.remove(history)
    end
    for _, rec in ipairs(compacted) do
        table.insert(history, rec)
    end
    return history
end

---@param fieldId number
---@param farmId number
---@return boolean|nil isOwned (true=farm owns it, false=NPC/contract/other farm, nil=unknown)
function RHM_HarvestTracker.isFieldOwnedByFarm(fieldId, farmId)
    if not fieldId or fieldId == 0 then
        return nil
    end
    local farm = farmId or 1
    if fieldId < 0 then
        local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
        if scanner ~= nil then
            local comp = (scanner.getClientComponentByFieldId and scanner:getClientComponentByFieldId(farm, fieldId))
                      or (scanner.getServerComponentByFieldId and scanner:getServerComponentByFieldId(farm, fieldId))
            if comp ~= nil then
                return comp.isContract ~= true
            end
        end
        return true
    end
    if not g_farmlandManager or not g_farmlandManager.getFarmlandOwner then
        return nil
    end
    local fmlId = 0
    if g_fieldManager and g_fieldManager.getFieldById then
        local field = g_fieldManager:getFieldById(fieldId)
        if field then
            local fl = field.getFarmland and field:getFarmland()
            fmlId = field.farmlandId or (fl and (fl.id or fl.farmlandId))
                 or (field.farmland and (field.farmland.id or field.farmland.farmlandId)) or 0
            if (not fmlId or fmlId == 0) and g_farmlandManager.getFarmlandIdAtWorldPosition then
                local cx, cz = nil, nil
                if field.rootNode and field.rootNode ~= 0 and entityExists(field.rootNode) then
                    cx, _, cz = getWorldTranslation(field.rootNode)
                elseif field.node and field.node ~= 0 and entityExists(field.node) then
                    cx, _, cz = getWorldTranslation(field.node)
                elseif field.fieldPositionX and field.fieldPositionZ then
                    cx, cz = field.fieldPositionX, field.fieldPositionZ
                elseif field.posX and field.posZ then
                    cx, cz = field.posX, field.posZ
                end
                if cx and cz then
                    fmlId = g_farmlandManager:getFarmlandIdAtWorldPosition(cx, cz) or 0
                end
            end
        end
    end
    if (not fmlId or fmlId == 0) and g_farmlandManager.getFarmlandById and g_farmlandManager:getFarmlandById(fieldId) ~= nil then
        fmlId = fieldId
    end
    if fmlId and fmlId > 0 then
        local owner = g_farmlandManager:getFarmlandOwner(fmlId)
        if owner ~= nil then
            return owner == farm
        end
    end
    return nil
end

---EN: Detects whether a given field is currently an active contract / mission for the specified farm.
---UA: Визначає, чи є дане поле активним контрактом (місією) для заданої ферми.
---@param fieldId number
---@param farmId number
---@return boolean isContract
function RHM_HarvestTracker.isContractField(fieldId, farmId)
    if not fieldId or fieldId <= 0 then return false end
    local farm = farmId or 1

    -- Farmland ownership check: if our farm owns the farmland, it is never a contract
    if g_farmlandManager then
        local fmlId = 0
        if g_fieldManager and g_fieldManager.getFieldById then
            local field = g_fieldManager:getFieldById(fieldId)
            if field then
                fmlId = field.farmlandId or (field.farmland and (field.farmland.id or field.farmland.farmlandId))
                if (not fmlId or fmlId == 0) and g_farmlandManager.getFarmlandIdAtWorldPosition then
                    local cx, cz = nil, nil
                    if field.rootNode and field.rootNode ~= 0 and entityExists(field.rootNode) then
                        cx, _, cz = getWorldTranslation(field.rootNode)
                    elseif field.node and field.node ~= 0 and entityExists(field.node) then
                        cx, _, cz = getWorldTranslation(field.node)
                    elseif field.fieldPositionX and field.fieldPositionZ then
                        cx, cz = field.fieldPositionX, field.fieldPositionZ
                    elseif field.posX and field.posZ then
                        cx, cz = field.posX, field.posZ
                    end
                    if cx and cz then
                        fmlId = g_farmlandManager:getFarmlandIdAtWorldPosition(cx, cz)
                    end
                end
            end
        end

        if fmlId and fmlId > 0 and g_farmlandManager.getFarmlandOwner then
            local owner = g_farmlandManager:getFarmlandOwner(fmlId)
            if owner == farm then
                return false
            end
        end
    end

    -- Mission manager check for active harvest contracts accepted by this farm
    local mm = g_missionManager or (g_currentMission and g_currentMission.missionManager)
    if mm then
        local missions = nil
        if mm.getActiveMissions then
            missions = mm:getActiveMissions()
        elseif mm.getMissions then
            missions = mm:getMissions()
        elseif mm.missions then
            missions = mm.missions
        end

        if missions then
            for _, mission in pairs(missions) do
                local status = mission.status
                local isRunning = (MissionStatus and status == MissionStatus.RUNNING) or (status == 2)
                if isRunning and mission.farmId == farm then
                    local mField = mission.field
                    local mFieldId = mission.fieldId or (mField and ((mField.getId and mField:getId()) or mField.fieldId or mField.id))
                    if mFieldId == fieldId then
                        return true
                    end
                end
            end
        end
    end

    return false
end

---EN: Returns true if fid refers to a non-field / unbuyable road or border parcel rather than an authentic farm field.
---UA: Повертає true, якщо fid є не-польовою/дорожньою або некупівною ділянкою замість справжнього поля.
function RHM_HarvestTracker.isGhostNonFieldId(fid, farmId)
    if fid == nil or fid == 0 then
        return true
    end
    -- Negative IDs represent authentic player-plowed custom fields detected by RHM_FieldScanner
    if fid < 0 then
        return false
    end
    if g_fieldManager and g_fieldManager.getFieldById and g_fieldManager:getFieldById(fid) ~= nil then
        return false
    end
    local fId = farmId or 1
    if RHM_HarvestTracker.isContractField(fid, fId) then
        return false
    end
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner ~= nil then
        if (scanner.getServerComponentByFieldId and scanner:getServerComponentByFieldId(fId, fid) ~= nil)
           or (scanner.getClientComponentByFieldId and scanner:getClientComponentByFieldId(fId, fid) ~= nil) then
            return false
        end
    end
    if g_farmlandManager then
        local fml = (g_farmlandManager.getFarmlandById and g_farmlandManager:getFarmlandById(fid))
                 or (g_farmlandManager.farmlands and g_farmlandManager.farmlands[fid])
        if fml == nil then
            return true
        end
        if fml.showOnFarmlandsScreen == false then
            return true
        end
        local owner = (g_farmlandManager.getFarmlandOwner and g_farmlandManager:getFarmlandOwner(fid)) or fml.ownerFarmId or 0
        if owner ~= fId then
            return true
        end
    end
    return false
end

---EN: Resolves the active field object, field ID, and farmland ID for any world position.
---    Prioritizes RHM_FieldScanner ground-truth components, then falls back to g_fieldManager
---    only on arable buyable farmland (never fabricating fields from road/verge parcels).
---UA: Визначає об'єкт поля, ID поля та ID ділянки (farmland) для будь-якої світової координати.
---@param wx number World X coordinate
---@param wz number World Z coordinate
---@param vehicle table|nil Optional vehicle reference for helper/course/cutter inspection
---@return table|nil field Field object from g_fieldManager if located on a field, or nil
---@return number fieldId ID of the field (1..N, or < 0 for custom plowed field), or 0 if on non-field terrain / yard
---@return number farmlandId ID of the underlying farmland parcel (0 if outside map/road)
function RHM_HarvestTracker.getFieldAtWorldPosition(wx, wz, vehicle)
    if not wx or not wz then return nil, 0, 0 end

    -- 0. Authoritative RHM_FieldScanner ground-truth lookup (supports merged clusters, custom plowed fields, and contracts)
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner ~= nil then
        local farmId = (vehicle and vehicle.getOwnerFarmId and vehicle:getOwnerFarmId())
                    or (RHM_Api and RHM_Api.getActiveFarmId and RHM_Api.getActiveFarmId())
                    or (g_currentMission and g_currentMission.getFarmId and g_currentMission:getFarmId())
                    or 1
        local comp = (scanner.getServerComponentAt and scanner:getServerComponentAt(farmId, wx, wz)) or nil
        if comp == nil and scanner.hasClientScan and scanner:hasClientScan() and scanner.clientFarmId == farmId and scanner.getClientComponentAtWorldPos then
            comp = scanner:getClientComponentAtWorldPos(wx, wz)
        end
        if comp ~= nil and comp.masterFieldId ~= nil and comp.masterFieldId ~= 0 then
            local fmlId = (scanner.getFarmlandIdAt and scanner:getFarmlandIdAt(wx, wz)) or 0
            local fObj = (comp.masterFieldId > 0 and g_fieldManager and g_fieldManager.getFieldById and g_fieldManager:getFieldById(comp.masterFieldId)) or nil
            return fObj, comp.masterFieldId, fmlId
        end
    end

    if CpFieldUtil and CpFieldUtil.getFieldIdAtWorldPosition then
        local cpFid = CpFieldUtil.getFieldIdAtWorldPosition(wx, wz)
        if cpFid and cpFid > 0 then
            local fmlId = (g_farmlandManager and g_farmlandManager.getFarmlandIdAtWorldPosition and g_farmlandManager:getFarmlandIdAtWorldPosition(wx, wz)) or cpFid
            local f = (g_fieldManager and g_fieldManager.getFieldById and g_fieldManager:getFieldById(cpFid))
            return f, cpFid, fmlId
        end
    end

    -- 1. Try engine direct methods if available in GIANTS Engine 10
    if g_fieldManager then
        local f = (g_fieldManager.getFieldAtWorldPosition and g_fieldManager:getFieldAtWorldPosition(wx, wz))
               or (g_fieldManager.getFieldByWorldPosition and g_fieldManager:getFieldByWorldPosition(wx, wz))
        if f then
            local fid = (f.getId and f:getId()) or f.fieldId or f.id or 0
            if fid > 0 then
                local fFarmland = (f.getFarmland and f:getFarmland()) or f.farmland
                local fmlId = (fFarmland and ((fFarmland.getId and fFarmland:getId()) or fFarmland.id))
                           or f.farmlandId or (f.farmland and (f.farmland.id or f.farmland.farmlandId))
                           or (g_farmlandManager and g_farmlandManager.getFarmlandIdAtWorldPosition and g_farmlandManager:getFarmlandIdAtWorldPosition(wx, wz)) or 0
                return f, fid, fmlId
            end
        end
    end

    -- 2. Determine farmland object and farmlandId at the given coordinate
    local farmland = nil
    local fmlId = 0
    if g_farmlandManager then
        if g_farmlandManager.getFarmlandAtWorldPosition then
            farmland = g_farmlandManager:getFarmlandAtWorldPosition(wx, wz)
        end
        if farmland then
            fmlId = (farmland.getId and farmland:getId()) or farmland.id or 0
        elseif g_farmlandManager.getFarmlandIdAtWorldPosition then
            fmlId = g_farmlandManager:getFarmlandIdAtWorldPosition(wx, wz) or 0
        end
        if fmlId > 0 and not farmland and g_farmlandManager.getFarmlandById then
            farmland = g_farmlandManager:getFarmlandById(fmlId)
        end
    end

    local isNonBuyableParcel = (farmland ~= nil and farmland.showOnFarmlandsScreen == false)
    local isArablePos = true
    if scanner ~= nil and scanner.ensureInitialized and scanner:ensureInitialized() and scanner.isGroundArable then
        isArablePos = scanner:isGroundArable(wx, wz)
    elseif FSDensityMapUtil ~= nil and FSDensityMapUtil.getIsFieldAtWorldPos ~= nil then
        isArablePos = (FSDensityMapUtil.getIsFieldAtWorldPos(wx, wz) == true)
    end

    -- 3. FS25 GIANTS Engine 10 native: check if farmland has an authentic Field object attached (only on buyable arable ground)
    if farmland and not isNonBuyableParcel and isArablePos then
        local f = (farmland.getField and farmland:getField()) or farmland.field
        if f then
            local fid = (f.getId and f:getId()) or f.fieldId or f.id or f.fieldIndex or 0
            if fid > 0 then
                return f, fid, fmlId
            end
        end
    end

    -- Check FieldManager farmland mapping if present (only on buyable arable ground)
    if g_fieldManager and fmlId > 0 and not isNonBuyableParcel and isArablePos and g_fieldManager.farmlandIdFieldMapping then
        local f = g_fieldManager.farmlandIdFieldMapping[fmlId]
        if f then
            local fid = (f.getId and f:getId()) or f.fieldId or f.id or f.fieldIndex or 0
            if fid > 0 then
                return f, fid, fmlId
            end
        end
    end

    -- If position is outside map / outside any farmland, check attached implements (e.g. cutter ahead on field)
    if fmlId <= 0 and vehicle then
        local checkCutters = {}
        if rhm_Combine and rhm_Combine.getAllAttachedCutters then
            local cutters = rhm_Combine.getAllAttachedCutters(vehicle, vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine._attachedCuttersBuffer)
            for c, _ in pairs(cutters) do
                table.insert(checkCutters, c)
            end
        else
            if vehicle.spec_combine and vehicle.spec_combine.attachedCutters then
                for c, _ in pairs(vehicle.spec_combine.attachedCutters) do
                    table.insert(checkCutters, c)
                end
            end
            if vehicle.getAttachedImplements then
                for _, impl in pairs(vehicle:getAttachedImplements()) do
                    if impl.object and impl.object.spec_cutter then
                        table.insert(checkCutters, impl.object)
                    end
                end
            end
        end
        for _, c in ipairs(checkCutters) do
            if c.rootNode then
                local cx, _, cz = getWorldTranslation(c.rootNode)
                local cf, cfid, cfml = RHM_HarvestTracker.getFieldAtWorldPosition(cx, cz, nil)
                if cfid and cfid ~= 0 then
                    return cf, cfid, cfml
                end
            end
        end
        return nil, 0, 0
    end

    -- 4. Match against authentic registered fields in g_fieldManager (only on buyable arable ground)
    if g_fieldManager and fmlId > 0 and not isNonBuyableParcel and isArablePos then
        local fieldList = nil
        if g_fieldManager.getFields then
            fieldList = g_fieldManager:getFields()
        end
        if not fieldList or (type(fieldList) == "table" and next(fieldList) == nil) then
            fieldList = g_fieldManager.fields or g_fieldManager.fieldList or g_fieldManager.idToField
        end
        if not fieldList or (type(fieldList) == "table" and next(fieldList) == nil) then
            if g_fieldManager.getFieldByIndex then
                fieldList = {}
                for i = 1, 255 do
                    local f = g_fieldManager:getFieldByIndex(i)
                    if f then
                        table.insert(fieldList, f)
                    end
                end
            elseif g_fieldManager.getFieldById then
                fieldList = {}
                for id = 1, 255 do
                    local f = g_fieldManager:getFieldById(id)
                    if f then
                        table.insert(fieldList, f)
                    end
                end
            end
        end

        if fieldList then
            local bestField = nil
            local bestId = 0
            local bestDistSq = math.huge
            local fallbackField = nil
            local fallbackId = 0
            local maxAllowedDistSq = 800.0 * 800.0 -- Within 800 meters of field center

            for _, f in pairs(fieldList) do
                local fid = (f.getId and f:getId()) or f.fieldId or f.id or f.fieldIndex
                if fid and fid > 0 then
                    local fFarmland = (f.getFarmland and f:getFarmland()) or f.farmland
                    local ffml = (fFarmland and ((fFarmland.getId and fFarmland:getId()) or fFarmland.id))
                              or f.farmlandId or (f.farmland and (f.farmland.id or f.farmland.farmlandId))

                    local cx, cz = nil, nil
                    if f.getCenterOfFieldWorldPosition then
                        cx, cz = f:getCenterOfFieldWorldPosition()
                    elseif f.rootNode and f.rootNode ~= 0 and entityExists(f.rootNode) then
                        cx, _, cz = getWorldTranslation(f.rootNode)
                    elseif f.fieldPositionX and f.fieldPositionZ then
                        cx, cz = f.fieldPositionX, f.fieldPositionZ
                    elseif f.posX and f.posZ then
                        cx, cz = f.posX, f.posZ
                    end

                    if (not ffml or ffml == 0) and cx and cz and g_farmlandManager and g_farmlandManager.getFarmlandIdAtWorldPosition then
                        ffml = g_farmlandManager:getFarmlandIdAtWorldPosition(cx, cz)
                    end

                    -- Check if field belongs to this farmland parcel
                    if ffml == fmlId then
                        fallbackField = f
                        fallbackId = fid
                        if cx and cz then
                            local distSq = (cx - wx)^2 + (cz - wz)^2
                            if distSq < bestDistSq then
                                bestDistSq = distSq
                                bestField = f
                                bestId = fid
                            end
                        end
                    end
                end
            end

            if bestField and bestDistSq <= maxAllowedDistSq then
                return bestField, bestId, fmlId
            elseif fallbackField and fallbackId > 0 then
                return fallbackField, fallbackId, fmlId
            end
        end
    end

    -- Also check cutter node if combine is provided and fmlId did not find a field
    if vehicle then
        local cutters = nil
        if rhm_Combine and rhm_Combine.getAllAttachedCutters then
            cutters = rhm_Combine.getAllAttachedCutters(vehicle, vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine._attachedCuttersBuffer)
        elseif vehicle.spec_combine and vehicle.spec_combine.attachedCutters then
            cutters = vehicle.spec_combine.attachedCutters
        end
        if cutters then
            for c, _ in pairs(cutters) do
                if c.rootNode then
                    local cx, _, cz = getWorldTranslation(c.rootNode)
                    if math.abs(cx - wx) > 0.5 or math.abs(cz - wz) > 0.5 then
                        local cf, cfid, cfml = RHM_HarvestTracker.getFieldAtWorldPosition(cx, cz, nil)
                        if cfid and cfid ~= 0 then
                            return cf, cfid, cfml
                        end
                    end
                end
            end
        end
    end

    -- Farmland exists (fmlId > 0), but no field is registered on it (e.g. farm yard, woods, empty meadows)
    return nil, 0, fmlId
end

---Resolves authentic diesel tank fill unit index on motorized carrier
function RHM_HarvestTracker.getFuelFillUnitIndex(carrier)
    if not carrier or not carrier.getFillUnitFillLevel then
        return nil
    end

    local dieselIdx = g_fillTypeManager and g_fillTypeManager:getFillTypeIndexByName("DIESEL")
    if dieselIdx and carrier.getConsumerFillUnitIndex then
        local idx = carrier:getConsumerFillUnitIndex(dieselIdx)
        if idx then
            return idx
        end
    end

    if carrier.spec_motorized and carrier.spec_motorized.consumers then
        for _, consumer in ipairs(carrier.spec_motorized.consumers) do
            if consumer.fillType == dieselIdx or (dieselIdx and consumer.fillType == dieselIdx) then
                if consumer.fillUnitIndex then
                    return consumer.fillUnitIndex
                end
            end
        end
    end

    if carrier.getFillUnits and dieselIdx then
        for idx, unit in ipairs(carrier:getFillUnits()) do
            if unit.fillType == dieselIdx or (unit.supportedFillTypes and unit.supportedFillTypes[dieselIdx]) then
                return idx
            end
        end
    end

    if carrier.spec_motorized and carrier.spec_motorized.fuelFillUnitIndex then
        return carrier.spec_motorized.fuelFillUnitIndex
    end

    return nil
end

---Processes a single harvesting simulation tick on the server
function RHM_HarvestTracker:onCombineHarvestTick(combine, farmId, liters, massKg, areaHa, fieldId, totalLossPct, lossReasons, speedKmh, loadRatio, dt, lostLitersParam)
    if not g_currentMission:getIsServer() then return end
    if liters <= 0 then return end

    local farm = self:getFarmData(farmId)
    local machineKey = RHM_HarvestTracker.getMachineKey(combine)
    local trip = farm.currentTrip

    -- Maintain per-machine trip record
    farm.combineTrips = farm.combineTrips or {}
    if not farm.combineTrips[machineKey] then
        if trip and (trip.harvestedLiters or 0) > 0 and (trip.lastMachineKey == nil or trip.lastMachineKey == machineKey) then
            farm.combineTrips[machineKey] = {
                fieldId = trip.fieldId or 0,
                isContract = trip.isContract or false,
                cropName = trip.cropName or "--",
                fillTypeIndex = trip.fillTypeIndex or FillType.UNKNOWN,
                harvestedAreaHa = trip.harvestedAreaHa or 0,
                harvestedLiters = trip.harvestedLiters or 0,
                harvestedMassKg = trip.harvestedMassKg or 0,
                lostLiters = trip.lostLiters or 0,
                lossMoney = trip.lossMoney or 0,
                fuelUsedL = trip.fuelUsedL or 0,
                sessionDuration = trip.sessionDuration or 0,
                avgSpeedSum = trip.avgSpeedSum or 0,
                avgSpeedCount = trip.avgSpeedCount or 0,
                avgLoadSum = trip.avgLoadSum or 0,
                avgLoadCount = trip.avgLoadCount or 0,
                efficiencyRank = trip.efficiencyRank or RHM_HarvestTracker.RANK_A,
                reasons = {
                    speed = trip.reasons and trip.reasons.speed or 0,
                    settings = trip.reasons and trip.reasons.settings or 0,
                    moisture = trip.reasons and trip.reasons.moisture or 0,
                    wear = trip.reasons and trip.reasons.wear or 0,
                    slope = trip.reasons and trip.reasons.slope or 0
                },
                isActive = true
            }
        else
            farm.combineTrips[machineKey] = {
                fieldId = 0,
                isContract = false,
                cropName = "--",
                fillTypeIndex = FillType.UNKNOWN,
                harvestedAreaHa = 0,
                harvestedLiters = 0,
                harvestedMassKg = 0,
                lostLiters = 0,
                lossMoney = 0,
                fuelUsedL = 0,
                sessionDuration = 0,
                avgSpeedSum = 0,
                avgSpeedCount = 0,
                avgLoadSum = 0,
                avgLoadCount = 0,
                efficiencyRank = RHM_HarvestTracker.RANK_A,
                reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                isActive = true
            }
        end
    end
    local mTrip = farm.combineTrips[machineKey]
    if mTrip and not mTrip.reasons then
        mTrip.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
    end
    if trip and not trip.reasons then
        trip.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
    end

    -- Check if player is currently in this combine (supports local singleplayer & remote Dedicated Server clients)
    local isPlayerInThisCombine = false
    if combine.getIsEntered and combine:getIsEntered() then
        isPlayerInThisCombine = true
    elseif combine.rootVehicle and combine.rootVehicle.getIsEntered and combine.rootVehicle:getIsEntered() then
        isPlayerInThisCombine = true
    elseif combine.spec_enterable and combine.spec_enterable.isEntered then
        isPlayerInThisCombine = true
    elseif combine.getIsControlled and combine:getIsControlled() then
        isPlayerInThisCombine = true
    elseif combine.rootVehicle and combine.rootVehicle.getIsControlled and combine.rootVehicle:getIsControlled() then
        isPlayerInThisCombine = true
    elseif combine.getControllerName and combine:getControllerName() ~= "" then
        isPlayerInThisCombine = true
    elseif combine.spec_enterable and (combine.spec_enterable.playerStyle ~= nil or (combine.spec_enterable.controllerFarmId and combine.spec_enterable.controllerFarmId ~= 0)) then
        isPlayerInThisCombine = true
    end

    -- If player is sitting in this combine, or no master machine set yet, or same machine, update farm.currentTrip
    local updateFarmTrip = isPlayerInThisCombine or (trip.lastMachineKey == nil) or (trip.lastMachineKey == machineKey)

    -- Auto-reset: Check for automatic field or crop transition for THIS specific combine
    local autoResetMode = 1
    if g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.autoResetTripMode then
        autoResetMode = g_realisticHarvestManager.settings.autoResetTripMode
    elseif farm.farmSettings and farm.farmSettings.autoResetMode ~= nil then
        autoResetMode = farm.farmSettings.autoResetMode
    elseif farm.farmSettings and farm.farmSettings.autoResetOnFieldChange == false then
        autoResetMode = 3
    end

    -- Targeted server BFS scan of the active field being harvested right now
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    local activeComp = nil
    if scanner ~= nil and scanner.onCombineActiveAt ~= nil then
        local scanWx, scanWz = nil, nil
        if rhm_Combine and rhm_Combine.getAllAttachedCutters then
            local cutters = rhm_Combine.getAllAttachedCutters(combine, combine.spec_rhm_Combine and combine.spec_rhm_Combine._attachedCuttersBuffer)
            if cutters then
                for cutter, _ in pairs(cutters) do
                    if cutter.rootNode and (not cutter.getIsTurnedOn or cutter:getIsTurnedOn()) then
                        local cx, _, cz = getWorldTranslation(cutter.rootNode)
                        scanWx, scanWz = cx, cz
                        break
                    end
                end
            end
        end
        if not scanWx and combine and combine.rootNode then
            local cx, _, cz = getWorldTranslation(combine.rootNode)
            scanWx, scanWz = cx, cz
        end
        if scanWx ~= nil and scanWz ~= nil then
            local curFillType = (combine.spec_rhm_Combine and combine.spec_rhm_Combine.lastFillType) or FillType.UNKNOWN
            local preContract = (fieldId > 0) and RHM_HarvestTracker.isContractField(fieldId, farmId) or false
            activeComp = scanner:onCombineActiveAt(farmId, scanWx, scanWz, curFillType, preContract, combine)
            if activeComp ~= nil and activeComp.masterFieldId ~= nil and activeComp.masterFieldId ~= 0 then
                fieldId = activeComp.masterFieldId
            end
        end
    end

    if activeComp == nil and fieldId > 0 and RHM_HarvestTracker.isGhostNonFieldId(fieldId, farmId) then
        fieldId = 0
    end

    if mTrip then
        local currentMaster = self:getMasterFieldId(farmId, mTrip.fieldId)
        local newMaster = (fieldId ~= 0) and self:getMasterFieldId(farmId, fieldId) or 0

        -- If candidate fieldId already belongs to the same cluster master as the active trip,
        -- harmonize fieldId immediately without triggering a false field change
        if currentMaster ~= 0 and newMaster ~= 0 and currentMaster == newMaster then
            fieldId = currentMaster
            mTrip.fieldId = currentMaster
            if updateFarmTrip then
                trip.fieldId = currentMaster
            end
        elseif fieldId > 0 and activeComp == nil and mTrip._rhmLastProactiveCheckField ~= fieldId then
            mTrip._rhmLastProactiveCheckField = fieldId
            newMaster = self:getMasterFieldId(farmId, fieldId)
        end

        local currentFillType = (combine.spec_rhm_Combine and combine.spec_rhm_Combine.lastFillType) or FillType.UNKNOWN
        local cropChanged = (currentFillType ~= FillType.UNKNOWN 
                            and mTrip.fillTypeIndex ~= FillType.UNKNOWN 
                            and mTrip.fillTypeIndex ~= currentFillType 
                            and (mTrip.harvestedLiters or 0) > 50)
        currentMaster = self:getMasterFieldId(farmId, mTrip.fieldId)
        newMaster = (fieldId ~= 0) and self:getMasterFieldId(farmId, fieldId) or 0
        local fieldChanged = (newMaster ~= 0 and currentMaster ~= 0 and currentMaster ~= newMaster and ((mTrip.harvestedLiters or 0) > 50 or (mTrip.harvestedAreaHa or 0) > 0.01))

        local shouldReset = false

        if autoResetMode == 1 then -- Mode 1: Smart (Merged fields protected via graph clustering)
            if cropChanged then
                shouldReset = true
                rhm_log(string.format("[RHM_HarvestTracker] Crop changed during operation -> archiving session for Field %d", currentMaster))
            elseif fieldChanged then
                -- Check if newMaster is physically connected / adjacent to currentMaster
                local isConnected = self:areFieldsPhysicallyConnected(farmId, currentMaster, newMaster, true)

                if isConnected then
                    -- Merged fields: Continuous harvesting across boundaries
                    -- Automatically cluster these fields and run transitive BFS expansion
                    self:clusterFields(farmId, currentMaster, newMaster)
                    self:discoverAndClusterMergedFields(farmId, currentMaster, combine)
                    local unifiedMaster = self:getMasterFieldId(farmId, currentMaster)
                    fieldId = unifiedMaster
                    mTrip.fieldId = unifiedMaster
                    if updateFarmTrip then
                        trip.fieldId = unifiedMaster
                    end
                    shouldReset = false
                    rhm_log(string.format("[RHM_HarvestTracker] Harvest crossed boundary: connected Field %d merged under Master Field %d", newMaster, unifiedMaster))
                else
                    -- Wait for active initial BFS scan of this field before concluding it is disconnected
                    if scanner ~= nil and scanner.serverJobs ~= nil and scanner.serverJobs[farmId] ~= nil then
                        shouldReset = false
                    else
                        -- Distinct, separate, unconnected field across the map!
                        -- Archive previous session and start fresh trip for the new field
                        shouldReset = true
                        rhm_log(string.format("[RHM_HarvestTracker] Field change to separate unconnected Field %d (Previous: %d) -> archiving session", newMaster, currentMaster))
                    end
                end
            else
                -- Same master or single field: harmonize field IDs to cluster master
                if currentMaster > 0 then
                    fieldId = currentMaster
                    mTrip.fieldId = currentMaster
                    if updateFarmTrip then
                        trip.fieldId = currentMaster
                    end
                end
            end
        elseif autoResetMode == 2 then -- Mode 2: Crop Change Only
            if cropChanged then
                shouldReset = true
            elseif fieldId > 0 and mTrip.fieldId ~= fieldId then
                mTrip.fieldId = fieldId
                if updateFarmTrip then
                    trip.fieldId = fieldId
                end
            end
        elseif autoResetMode == 3 then -- Mode 3: Disabled (Manual Only)
            if fieldId > 0 and mTrip.fieldId ~= fieldId then
                mTrip.fieldId = fieldId
                if updateFarmTrip then
                    trip.fieldId = fieldId
                end
            end
        end

        if shouldReset then
            local record = self:archiveAndResetCombineTrip(farmId, machineKey, combine)
            if g_currentMission:getIsServer() and g_server then
                g_server:broadcastEvent(RHM_HarvestResetTripEvent.new(farmId, combine, type(record) == "table" and record or nil, machineKey), nil, nil, nil)
            end
            mTrip = farm.combineTrips[machineKey]
            trip = farm.currentTrip
        end
    end

    if updateFarmTrip then
        trip.lastMachineKey = machineKey
    end

    local isContract = RHM_HarvestTracker.isContractField(fieldId, farmId)
    if fieldId ~= 0 then
        if updateFarmTrip then
            trip.fieldId = fieldId
            trip.isContract = isContract
        end
        mTrip.fieldId = fieldId
        mTrip.isContract = isContract
    end

    -- Update crop type (never record utility liquids like DIESEL/DEF/WATER as harvested crop)
    local fillTypeIndex = combine.spec_rhm_Combine and combine.spec_rhm_Combine.lastFillType or FillType.UNKNOWN
    if fillTypeIndex ~= FillType.UNKNOWN then
        local desc = g_fillTypeManager:getFillTypeByIndex(fillTypeIndex)
        if desc and desc.name and not RHM_HarvestTracker.isNonCropUtilityName(desc.name) then
            if updateFarmTrip then
                trip.fillTypeIndex = fillTypeIndex
                trip.cropName = desc.name
            end
            mTrip.fillTypeIndex = fillTypeIndex
            mTrip.cropName = desc.name
        end
    end

    -- Compute authentic physical diesel fuel consumption from vehicle engine
    local carrier = (rhm_Combine and rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(combine)) or combine
    local fuelThisTick = 0
    local fuelUnitIndex = RHM_HarvestTracker.getFuelFillUnitIndex(carrier)

    if carrier and fuelUnitIndex and carrier.getFillUnitFillLevel then
        local currentFuel = carrier:getFillUnitFillLevel(fuelUnitIndex) or 0
        local lastFuel = carrier._rhmLastHarvestFuel
        if lastFuel ~= nil and currentFuel >= 0 then
            local diff = lastFuel - currentFuel
            -- Positive drop within realistic operating range for harvest interval (0.0001 to 5.0 L)
            if diff > 0.0001 and diff < 5.0 then
                fuelThisTick = diff
                carrier._rhmLastHarvestFuel = currentFuel
            elseif diff < -0.1 then
                -- Tank refueled during field operation
                carrier._rhmLastHarvestFuel = currentFuel
            end
        else
            carrier._rhmLastHarvestFuel = currentFuel
        end
    elseif carrier and carrier.spec_motorized and carrier.spec_motorized.lastFuelUsage
        and carrier.spec_motorized.lastFuelUsage > 0
        and carrier.spec_motorized.lastFuelUsage <= 600.0 then
        -- Secondary fallback only if tank fillUnit level is unavailable (reject engine 1-liter flush spikes)
        fuelThisTick = (carrier.spec_motorized.lastFuelUsage / 3600000.0) * dt
    end

    -- Accumulate harvest throughput, fuel, and volume-weighted crop quality
    local cSpec = combine and combine.spec_rhm_Combine
    local lcQual = cSpec and cSpec.loadCalculator
    local hasQual = (liters > 0 and ((lcQual ~= nil and lcQual.hasQualitySupport == true) or (cSpec ~= nil and cSpec.data ~= nil and cSpec.data.hasQualitySupport == true)))
    local curImp = hasQual and ((lcQual ~= nil and lcQual.hasQualitySupport and lcQual.impurityPct) or (cSpec and cSpec.data and cSpec.data.impurityPct) or 0) or 0
    local curCrk = hasQual and ((lcQual ~= nil and lcQual.hasQualitySupport and lcQual.crackedPct) or (cSpec and cSpec.data and cSpec.data.crackedPct) or 0) or 0
    local curWetEx = 0
    if hasQual then
        local mTypeQ = (cSpec and ((cSpec.combineMemory and cSpec.combineMemory.machineType) or cSpec.machineType)) or "grain"
        local isRootQ = (mTypeQ == "root") or ((cSpec and cSpec.data and cSpec.data.moistureMode) == "soil")
        local hasExtMoist = (RHM_MoistureAdapter and RHM_MoistureAdapter.hasExternalPricingProvider
            and RHM_MoistureAdapter.hasExternalPricingProvider()) or false
        local isMoistOn = not (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableMoisture == false)
        if not (isRootQ or hasExtMoist or not isMoistOn) then
            local curM = (lcQual and lcQual.currentMoisture) or (cSpec and cSpec.data and cSpec.data.moisture) or 0
            local curLim = (lcQual and lcQual.currentMoistureLimit) or (cSpec and cSpec.data and cSpec.data.moistureLimit) or 14.5
            if curM > 0.1 and curM > curLim then
                curWetEx = curM - curLim
            end
        end
    end

    if updateFarmTrip then
        trip.harvestedLiters = trip.harvestedLiters + liters
        trip.harvestedMassKg = trip.harvestedMassKg + massKg
        trip.harvestedAreaHa = trip.harvestedAreaHa + areaHa
        trip.fuelUsedL = (trip.fuelUsedL or 0) + fuelThisTick
        trip.sessionDuration = trip.sessionDuration + (dt * 0.001)
        trip.isActive = true
        if hasQual then
            trip.qualityImpSum = (trip.qualityImpSum or 0) + curImp * liters
            trip.qualityCrkSum = (trip.qualityCrkSum or 0) + curCrk * liters
            trip.qualityVolL = (trip.qualityVolL or 0) + liters
            trip.qualityWetExSum = (trip.qualityWetExSum or 0) + curWetEx * liters
        end
    end

    mTrip.harvestedLiters = mTrip.harvestedLiters + liters
    mTrip.harvestedMassKg = mTrip.harvestedMassKg + massKg
    mTrip.harvestedAreaHa = mTrip.harvestedAreaHa + areaHa
    mTrip.fuelUsedL = (mTrip.fuelUsedL or 0) + fuelThisTick
    mTrip.sessionDuration = mTrip.sessionDuration + (dt * 0.001)
    mTrip.isActive = true
    if hasQual then
        mTrip.qualityImpSum = (mTrip.qualityImpSum or 0) + curImp * liters
        mTrip.qualityCrkSum = (mTrip.qualityCrkSum or 0) + curCrk * liters
        mTrip.qualityVolL = (mTrip.qualityVolL or 0) + liters
        mTrip.qualityWetExSum = (mTrip.qualityWetExSum or 0) + curWetEx * liters
    end

    if combine and combine.spec_rhm_Combine then
        combine.spec_rhm_Combine.trip = mTrip
        if rhm_Combine and rhm_Combine.raiseDataDirty then
            rhm_Combine.raiseDataDirty(combine)
        end
    end

    -- Calculate physical loss liters
    local wearLossPct = (lossReasons and lossReasons.wearPct) or 0
    local physicalLossPct = math.max(0, totalLossPct - wearLossPct)
    local lostLiters = lostLitersParam or (liters * (physicalLossPct / 100.0))
    if updateFarmTrip then
        trip.lostLiters = trip.lostLiters + lostLiters
    end
    mTrip.lostLiters = mTrip.lostLiters + lostLiters

    -- Calculate financial loss value using economy manager price
    local pricePerLiter = 0.35 -- standard baseline fallback
    if g_currentMission and g_currentMission.economyManager and fillTypeIndex ~= FillType.UNKNOWN then
        if g_currentMission.economyManager.getPricePerLiter then
            pricePerLiter = g_currentMission.economyManager:getPricePerLiter(fillTypeIndex) or pricePerLiter
        elseif g_currentMission.economyManager.getCostPerLiter then
            pricePerLiter = g_currentMission.economyManager:getCostPerLiter(fillTypeIndex) or pricePerLiter
        end
    end
    if pricePerLiter <= 0 and fillTypeIndex ~= FillType.UNKNOWN then
        local ft = g_fillTypeManager:getFillTypeByIndex(fillTypeIndex)
        if ft and ft.pricePerLiter and ft.pricePerLiter > 0 then
            pricePerLiter = ft.pricePerLiter
        end
    end
    local lossMoneyThisTick = (lostLiters * pricePerLiter)
    if updateFarmTrip then
        trip.lossMoney = trip.lossMoney + lossMoneyThisTick
    end
    mTrip.lossMoney = mTrip.lossMoney + lossMoneyThisTick

    -- Partition loss reasons proportionally (including calibration/settings)
    if lossReasons and lostLiters > 0 then
        if mTrip and not mTrip.reasons then
            mTrip.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
        end
        if updateFarmTrip and trip and not trip.reasons then
            trip.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
        end
        local sumPcts = (lossReasons.speedPct or 0) + (lossReasons.settingsPct or 0) + (lossReasons.moisturePct or 0) + (lossReasons.wearPct or 0) + (lossReasons.slopePct or 0)
        if sumPcts > 0.001 then
            local spdAdd = lostLiters * ((lossReasons.speedPct or 0) / sumPcts)
            local setAdd = lostLiters * ((lossReasons.settingsPct or 0) / sumPcts)
            local mstAdd = lostLiters * ((lossReasons.moisturePct or 0) / sumPcts)
            local wearAdd = lostLiters * ((lossReasons.wearPct or 0) / sumPcts)
            local slpAdd = lostLiters * ((lossReasons.slopePct or 0) / sumPcts)

            if updateFarmTrip then
                trip.reasons.speed = (trip.reasons.speed or 0) + spdAdd
                trip.reasons.settings = (trip.reasons.settings or 0) + setAdd
                trip.reasons.moisture = (trip.reasons.moisture or 0) + mstAdd
                trip.reasons.wear = (trip.reasons.wear or 0) + wearAdd
                trip.reasons.slope = (trip.reasons.slope or 0) + slpAdd
            end

            mTrip.reasons.speed = (mTrip.reasons.speed or 0) + spdAdd
            mTrip.reasons.settings = (mTrip.reasons.settings or 0) + setAdd
            mTrip.reasons.moisture = (mTrip.reasons.moisture or 0) + mstAdd
            mTrip.reasons.wear = (mTrip.reasons.wear or 0) + wearAdd
            mTrip.reasons.slope = (mTrip.reasons.slope or 0) + slpAdd
        else
            if updateFarmTrip then
                trip.reasons.speed = (trip.reasons.speed or 0) + lostLiters
            end
            mTrip.reasons.speed = (mTrip.reasons.speed or 0) + lostLiters
        end
    end

    -- Rolling averages for speed and load
    if speedKmh and speedKmh > 0.5 then
        if updateFarmTrip then
            trip.avgSpeedSum = trip.avgSpeedSum + speedKmh
            trip.avgSpeedCount = trip.avgSpeedCount + 1
        end
        mTrip.avgSpeedSum = mTrip.avgSpeedSum + speedKmh
        mTrip.avgSpeedCount = mTrip.avgSpeedCount + 1
    end
    if loadRatio and loadRatio > 0.05 then
        if updateFarmTrip then
            trip.avgLoadSum = trip.avgLoadSum + loadRatio
            trip.avgLoadCount = trip.avgLoadCount + 1
        end
        mTrip.avgLoadSum = mTrip.avgLoadSum + loadRatio
        mTrip.avgLoadCount = mTrip.avgLoadCount + 1
    end

    -- Update overall trip efficiency rank
    if updateFarmTrip then
        local totalBioVolume = trip.harvestedLiters + trip.lostLiters
        local overallLossPct = (totalBioVolume > 0) and ((trip.lostLiters / totalBioVolume) * 100.0) or 0
        trip.efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(overallLossPct)
    end

    local mTotalBio = mTrip.harvestedLiters + mTrip.lostLiters
    local mLossPct = (mTotalBio > 0) and ((mTrip.lostLiters / mTotalBio) * 100.0) or 0
    mTrip.efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(mLossPct)

    -- Mirror to combine instance directly if RHM-hooked
    if combine.spec_rhm_Combine then
        combine.spec_rhm_Combine.trip = mTrip
    end

    -- Update fleet statistics for this combine
    local isMission, isLeased = RHM_HarvestTracker.getVehicleRentalState(combine)
    local rawName = (combine.getFullName and combine:getFullName()) or (combine.getName and combine:getName()) or "Harvester"
    local cleanName = RHM_HarvestTracker.stripHelperSuffix(rawName)
    local machineKey = RHM_HarvestTracker.getMachineKey(combine)
    if not farm.fleetStats[machineKey] then
        farm.fleetStats[machineKey] = {
            name = cleanName,
            workSeconds = 0,
            totalHarvested = 0,
            totalLost = 0,
            isMission = isMission,
            isLeased = isLeased
        }
    end
    local fleetEntry = farm.fleetStats[machineKey]
    fleetEntry.name = cleanName
    if isMission then fleetEntry.isMission = true end
    if isLeased then fleetEntry.isLeased = true end
    fleetEntry.workSeconds = fleetEntry.workSeconds + (dt * 0.001)
    fleetEntry.totalHarvested = fleetEntry.totalHarvested + liters
    fleetEntry.totalLost = fleetEntry.totalLost + lostLiters

    -- Year-by-Year Season Aggregation (continuous tracking across game years)
    local currentYear = 1
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
        currentYear = g_currentMission.environment.currentYear
    end
    farm.yearlyStats = farm.yearlyStats or {}
    if not farm.yearlyStats[currentYear] then
        farm.yearlyStats[currentYear] = {
            year = currentYear,
            harvestedLiters = 0,
            harvestedMassKg = 0,
            harvestedAreaHa = 0,
            lostLiters = 0,
            lossMoney = 0,
            fuelUsedL = 0,
            sessionDuration = 0,
            avgSpeedSum = 0,
            avgSpeedCount = 0,
            avgLoadSum = 0,
            avgLoadCount = 0,
            fieldOperations = 0,
            reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
            cropVolumes = {}
        }
    end
    local yStat = farm.yearlyStats[currentYear]
    yStat.harvestedLiters = yStat.harvestedLiters + liters
    yStat.harvestedMassKg = yStat.harvestedMassKg + massKg
    yStat.harvestedAreaHa = yStat.harvestedAreaHa + areaHa
    yStat.fuelUsedL = (yStat.fuelUsedL or 0) + fuelThisTick
    yStat.sessionDuration = yStat.sessionDuration + (dt * 0.001)
    yStat.lostLiters = yStat.lostLiters + lostLiters
    yStat.lossMoney = yStat.lossMoney + lossMoneyThisTick
    if hasQual then
        yStat.qualityImpSum = (yStat.qualityImpSum or 0) + curImp * liters
        yStat.qualityCrkSum = (yStat.qualityCrkSum or 0) + curCrk * liters
        yStat.qualityVolL = (yStat.qualityVolL or 0) + liters
        yStat.qualityWetExSum = (yStat.qualityWetExSum or 0) + curWetEx * liters
    end

    if speedKmh and speedKmh > 0.5 then
        yStat.avgSpeedSum = yStat.avgSpeedSum + speedKmh
        yStat.avgSpeedCount = yStat.avgSpeedCount + 1
    end
    if loadRatio and loadRatio > 0.05 then
        yStat.avgLoadSum = yStat.avgLoadSum + loadRatio
        yStat.avgLoadCount = yStat.avgLoadCount + 1
    end

    if lossReasons and lostLiters > 0 then
        local sumPcts = (lossReasons.speedPct or 0) + (lossReasons.settingsPct or 0) + (lossReasons.moisturePct or 0) + (lossReasons.wearPct or 0) + (lossReasons.slopePct or 0)
        if sumPcts > 0.001 then
            yStat.reasons.speed = (yStat.reasons.speed or 0) + (lostLiters * ((lossReasons.speedPct or 0) / sumPcts))
            yStat.reasons.settings = (yStat.reasons.settings or 0) + (lostLiters * ((lossReasons.settingsPct or 0) / sumPcts))
            yStat.reasons.moisture = (yStat.reasons.moisture or 0) + (lostLiters * ((lossReasons.moisturePct or 0) / sumPcts))
            yStat.reasons.wear = (yStat.reasons.wear or 0) + (lostLiters * ((lossReasons.wearPct or 0) / sumPcts))
            yStat.reasons.slope = (yStat.reasons.slope or 0) + (lostLiters * ((lossReasons.slopePct or 0) / sumPcts))
        else
            yStat.reasons.speed = (yStat.reasons.speed or 0) + lostLiters
        end
    end

    local mCrop = mTrip and mTrip.cropName
    local tCrop = trip and trip.cropName
    local activeCropName = (mCrop and mCrop ~= "" and mCrop ~= "--" and mCrop ~= "UNKNOWN" and mCrop)
        or (tCrop and tCrop ~= "" and tCrop ~= "--" and tCrop ~= "UNKNOWN" and tCrop)
        or mCrop or tCrop
    if activeCropName and activeCropName ~= "UNKNOWN" and activeCropName ~= "--" and activeCropName ~= ""
        and not RHM_HarvestTracker.isNonCropUtilityName(activeCropName) then
        yStat.cropVolumes = yStat.cropVolumes or {}
        yStat.cropVolumes[activeCropName] = (yStat.cropVolumes[activeCropName] or 0) + liters
    end

    -- Field-by-Field Farm Statistics Accumulation (parallel primary crop + strawStats)
    if fieldId ~= 0 then
        local isStrawTick = RHM_HarvestTracker.isStrawCropName(activeCropName)
        farm.fieldStats = farm.fieldStats or {}
        if not farm.fieldStats[fieldId] then
            farm.fieldStats[fieldId] = {
                fieldId = fieldId,
                harvestedLiters = 0,
                harvestedMassKg = 0,
                harvestedAreaHa = 0,
                lostLiters = 0,
                lossMoney = 0,
                fuelUsedL = 0,
                sessionDuration = 0,
                avgSpeedSum = 0,
                avgSpeedCount = 0,
                avgLoadSum = 0,
                avgLoadCount = 0,
                isContract = isContract,
                lastCrop = (not isStrawTick and activeCropName) or "--",
                lastCropName = (not isStrawTick and activeCropName) or "--",
                operationsCount = 0,
                lastYear = currentYear,
                reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                cropVolumes = {},
                strawStats = nil
            }
        else
            local fStat = farm.fieldStats[fieldId]
            local prevCrop = fStat.lastCrop or fStat.lastCropName or "--"
            local prevYear = fStat.lastYear or currentYear
            local isNewYear = (currentYear > prevYear)

            if isNewYear then
                if (fStat.harvestedAreaHa or 0) >= 0.04 or (fStat.harvestedLiters or 0) >= 250 then
                    local totalBio = (fStat.harvestedLiters or 0) + (fStat.lostLiters or 0)
                    local lossPct = (totalBio > 0) and (((fStat.lostLiters or 0) / totalBio) * 100.0) or 0
                    insertOrMergeSeasonHistory(farm, {
                        year = prevYear,
                        fieldId = fieldId,
                        isContract = (fStat.isContract == true) or isContract,
                        cropName = prevCrop,
                        harvested = fStat.harvestedLiters or 0,
                        harvestedMassKg = fStat.harvestedMassKg or 0,
                        lost = fStat.lostLiters or 0,
                        lossMoney = fStat.lossMoney or 0,
                        fuelUsed = fStat.fuelUsedL or 0,
                        sessionDuration = fStat.sessionDuration or 0,
                        areaHa = fStat.harvestedAreaHa or 0,
                        qualityImpSum = fStat.qualityImpSum or 0,
                        qualityCrkSum = fStat.qualityCrkSum or 0,
                        qualityVolL = fStat.qualityVolL or 0,
                        qualityWetExSum = fStat.qualityWetExSum or 0,
                        efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(lossPct),
                        dominantReason = RHM_HarvestTracker.getDominantLossFactor(fStat.reasons),
                        timestamp = (getDate and getDate("%Y-%m-%d %H:%M:%S")) or (g_currentMission and g_currentMission.time) or 0
                    })
                    self:getPendingFarmSync(farmId).seasonHistory = farm.seasonHistory
                end
                if fStat.strawStats and ((fStat.strawStats.harvestedAreaHa or 0) >= 0.04 or (fStat.strawStats.harvestedLiters or 0) >= 250) then
                    local ss = fStat.strawStats
                    local sBio = (ss.harvestedLiters or 0) + (ss.lostLiters or 0)
                    local sLossPct = (sBio > 0) and (((ss.lostLiters or 0) / sBio) * 100.0) or 0
                    insertOrMergeSeasonHistory(farm, {
                        year = prevYear,
                        fieldId = fieldId,
                        isContract = (fStat.isContract == true) or isContract,
                        cropName = "STRAW",
                        harvested = ss.harvestedLiters or 0,
                        harvestedMassKg = ss.harvestedMassKg or 0,
                        lost = ss.lostLiters or 0,
                        lossMoney = ss.lossMoney or 0,
                        fuelUsed = ss.fuelUsedL or 0,
                        sessionDuration = ss.sessionDuration or 0,
                        areaHa = ss.harvestedAreaHa or 0,
                        efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(sLossPct),
                        dominantReason = "speed",
                        timestamp = (getDate and getDate("%Y-%m-%d %H:%M:%S")) or (g_currentMission and g_currentMission.time) or 0
                    })
                    self:getPendingFarmSync(farmId).seasonHistory = farm.seasonHistory
                end
                fStat.harvestedLiters = 0
                fStat.harvestedMassKg = 0
                fStat.harvestedAreaHa = 0
                fStat.lostLiters = 0
                fStat.lossMoney = 0
                fStat.fuelUsedL = 0
                fStat.sessionDuration = 0
                fStat._lastDurationTimeMs = nil
                fStat.avgSpeedSum = 0
                fStat.avgSpeedCount = 0
                fStat.avgLoadSum = 0
                fStat.avgLoadCount = 0
                fStat.qualityImpSum = 0
                fStat.qualityCrkSum = 0
                fStat.qualityVolL = 0
                fStat.qualityWetExSum = 0
                fStat.isContract = isContract
                fStat.lastCrop = (not isStrawTick and activeCropName) or "--"
                fStat.lastCropName = fStat.lastCrop
                fStat.operationsCount = 0
                fStat.lastYear = currentYear
                fStat.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                fStat.cropVolumes = {}
                fStat.strawStats = nil
            elseif not isStrawTick then
                if RHM_HarvestTracker.isStrawCropName(prevCrop) then
                    -- Migrate legacy straw-only fStat into fStat.strawStats without overwriting grain crop
                    if (fStat.harvestedAreaHa or 0) > 0 or (fStat.harvestedLiters or 0) > 0 then
                        fStat.strawStats = fStat.strawStats or {
                            harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
                            lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0, operationsCount = 0
                        }
                        local ss = fStat.strawStats
                        ss.harvestedLiters = ss.harvestedLiters + (fStat.harvestedLiters or 0)
                        ss.harvestedMassKg = ss.harvestedMassKg + (fStat.harvestedMassKg or 0)
                        ss.harvestedAreaHa = ss.harvestedAreaHa + (fStat.harvestedAreaHa or 0)
                        ss.lostLiters = ss.lostLiters + (fStat.lostLiters or 0)
                        ss.lossMoney = ss.lossMoney + (fStat.lossMoney or 0)
                        ss.fuelUsedL = ss.fuelUsedL + (fStat.fuelUsedL or 0)
                        ss.sessionDuration = ss.sessionDuration + (fStat.sessionDuration or 0)
                        ss.operationsCount = ss.operationsCount + math.max(1, fStat.operationsCount or 1)
                    end
                    fStat.harvestedLiters = 0
                    fStat.harvestedMassKg = 0
                    fStat.harvestedAreaHa = 0
                    fStat.lostLiters = 0
                    fStat.lossMoney = 0
                    fStat.fuelUsedL = 0
                    fStat.sessionDuration = 0
                    fStat._lastDurationTimeMs = nil
                    fStat.qualityImpSum = 0
                    fStat.qualityCrkSum = 0
                    fStat.qualityVolL = 0
                    fStat.qualityWetExSum = 0
                    fStat.lastCrop = activeCropName or "--"
                    fStat.lastCropName = fStat.lastCrop
                    fStat.operationsCount = 0
                    fStat.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                    fStat.cropVolumes = {}
                else
                    local isNewCrop = (prevCrop ~= "--" and prevCrop ~= "UNKNOWN"
                        and activeCropName and activeCropName ~= "--" and activeCropName ~= "UNKNOWN" and prevCrop ~= activeCropName)
                    if isNewCrop then
                        local namedArchivedL = 0
                        local prevCropUp = string.upper(tostring(prevCrop))
                        local masterCheckFid = (fieldId > 0 and self.getMasterFieldId and self:getMasterFieldId(farmId, fieldId)) or fieldId
                        for _, histRec in ipairs(farm.seasonHistory or {}) do
                            if histRec.year == prevYear
                                and histRec.machineName ~= nil and histRec.machineName ~= ""
                                and string.upper(tostring(histRec.cropName or "")) == prevCropUp
                                and (histRec.isContract == true) == ((fStat.isContract == true) or isContract) then
                                local hMaster = (histRec.fieldId and histRec.fieldId > 0 and self.getMasterFieldId and self:getMasterFieldId(farmId, histRec.fieldId)) or (histRec.fieldId or 0)
                                if hMaster == masterCheckFid then
                                    namedArchivedL = namedArchivedL + (histRec.harvested or 0)
                                end
                            end
                        end
                        local shouldArchiveFStat = ((fStat.harvestedAreaHa or 0) >= 0.04 or (fStat.harvestedLiters or 0) >= 250)
                            and ((fStat.harvestedLiters or 0) > (namedArchivedL + 250))
                        if shouldArchiveFStat then
                            local totalBio = (fStat.harvestedLiters or 0) + (fStat.lostLiters or 0)
                            local lossPct = (totalBio > 0) and (((fStat.lostLiters or 0) / totalBio) * 100.0) or 0
                            insertOrMergeSeasonHistory(farm, {
                                year = prevYear,
                                fieldId = fieldId,
                                isContract = (fStat.isContract == true) or isContract,
                                cropName = prevCrop,
                                harvested = fStat.harvestedLiters or 0,
                                harvestedMassKg = fStat.harvestedMassKg or 0,
                                lost = fStat.lostLiters or 0,
                                lossMoney = fStat.lossMoney or 0,
                                fuelUsed = fStat.fuelUsedL or 0,
                                sessionDuration = fStat.sessionDuration or 0,
                                areaHa = fStat.harvestedAreaHa or 0,
                                qualityImpSum = fStat.qualityImpSum or 0,
                                qualityCrkSum = fStat.qualityCrkSum or 0,
                                qualityVolL = fStat.qualityVolL or 0,
                                qualityWetExSum = fStat.qualityWetExSum or 0,
                                efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(lossPct),
                                dominantReason = RHM_HarvestTracker.getDominantLossFactor(fStat.reasons),
                                timestamp = (getDate and getDate("%Y-%m-%d %H:%M:%S")) or (g_currentMission and g_currentMission.time) or 0
                            })
                            self:getPendingFarmSync(farmId).seasonHistory = farm.seasonHistory
                        end
                        fStat.harvestedLiters = 0
                        fStat.harvestedMassKg = 0
                        fStat.harvestedAreaHa = 0
                        fStat.lostLiters = 0
                        fStat.lossMoney = 0
                        fStat.fuelUsedL = 0
                        fStat.sessionDuration = 0
                        fStat._lastDurationTimeMs = nil
                        fStat.avgSpeedSum = 0
                        fStat.avgSpeedCount = 0
                        fStat.avgLoadSum = 0
                        fStat.avgLoadCount = 0
                        fStat.qualityImpSum = 0
                        fStat.qualityCrkSum = 0
                        fStat.qualityVolL = 0
                        fStat.qualityWetExSum = 0
                        fStat.isContract = isContract
                        fStat.lastCrop = activeCropName or "--"
                        fStat.lastCropName = fStat.lastCrop
                        fStat.operationsCount = 0
                        fStat.lastYear = currentYear
                        fStat.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                        fStat.cropVolumes = {}
                    end
                end
            end
        end

        local fStat = farm.fieldStats[fieldId]
        local dtMs = math.max(0, dt or 0)
        local nowMs = g_time or 0
        fStat.isContract = (fStat.isContract == true) or isContract
        fStat.lastYear = currentYear

        if isStrawTick then
            fStat.strawStats = fStat.strawStats or {
                harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
                lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0, operationsCount = 0
            }
            local ss = fStat.strawStats
            ss.harvestedLiters = (ss.harvestedLiters or 0) + liters
            ss.harvestedMassKg = (ss.harvestedMassKg or 0) + massKg
            ss.harvestedAreaHa = (ss.harvestedAreaHa or 0) + areaHa
            ss.fuelUsedL = (ss.fuelUsedL or 0) + fuelThisTick
            local strawDtMs = dtMs
            if nowMs > 0 then
                local lastMs = ss._lastDurationTimeMs
                if lastMs ~= nil and nowMs >= lastMs then
                    strawDtMs = math.min(dtMs, nowMs - lastMs)
                end
                if lastMs == nil or nowMs > lastMs then
                    ss._lastDurationTimeMs = nowMs
                end
            end
            ss.sessionDuration = (ss.sessionDuration or 0) + (strawDtMs * 0.001)
            ss.lostLiters = (ss.lostLiters or 0) + lostLiters
            ss.lossMoney = (ss.lossMoney or 0) + lossMoneyThisTick
        else
            fStat.harvestedLiters = (fStat.harvestedLiters or 0) + liters
            fStat.harvestedMassKg = (fStat.harvestedMassKg or 0) + massKg
            fStat.harvestedAreaHa = (fStat.harvestedAreaHa or 0) + areaHa
            fStat.fuelUsedL = (fStat.fuelUsedL or 0) + fuelThisTick
            local fieldDtMs = dtMs
            if nowMs > 0 then
                local lastMs = fStat._lastDurationTimeMs
                if lastMs ~= nil and nowMs >= lastMs then
                    fieldDtMs = math.min(dtMs, nowMs - lastMs)
                end
                if lastMs == nil or nowMs > lastMs then
                    fStat._lastDurationTimeMs = nowMs
                end
            end
            fStat.sessionDuration = (fStat.sessionDuration or 0) + (fieldDtMs * 0.001)
            fStat.lostLiters = (fStat.lostLiters or 0) + lostLiters
            fStat.lossMoney = (fStat.lossMoney or 0) + lossMoneyThisTick
            if hasQual then
                fStat.qualityImpSum = (fStat.qualityImpSum or 0) + curImp * liters
                fStat.qualityCrkSum = (fStat.qualityCrkSum or 0) + curCrk * liters
                fStat.qualityVolL = (fStat.qualityVolL or 0) + liters
                fStat.qualityWetExSum = (fStat.qualityWetExSum or 0) + curWetEx * liters
            end
            fStat.reasons = fStat.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
            if lossReasons and lostLiters > 0 then
                local sumPcts = (lossReasons.speedPct or 0) + (lossReasons.settingsPct or 0)
                    + (lossReasons.moisturePct or 0) + (lossReasons.wearPct or 0) + (lossReasons.slopePct or 0)
                if sumPcts > 0.001 then
                    fStat.reasons.speed = (fStat.reasons.speed or 0) + (lostLiters * ((lossReasons.speedPct or 0) / sumPcts))
                    fStat.reasons.settings = (fStat.reasons.settings or 0) + (lostLiters * ((lossReasons.settingsPct or 0) / sumPcts))
                    fStat.reasons.moisture = (fStat.reasons.moisture or 0) + (lostLiters * ((lossReasons.moisturePct or 0) / sumPcts))
                    fStat.reasons.wear = (fStat.reasons.wear or 0) + (lostLiters * ((lossReasons.wearPct or 0) / sumPcts))
                    fStat.reasons.slope = (fStat.reasons.slope or 0) + (lostLiters * ((lossReasons.slopePct or 0) / sumPcts))
                else
                    fStat.reasons.speed = (fStat.reasons.speed or 0) + lostLiters
                end
            end
            if activeCropName and activeCropName ~= "UNKNOWN" and activeCropName ~= "--" and activeCropName ~= ""
                and not RHM_HarvestTracker.isNonCropUtilityName(activeCropName) then
                fStat.lastCrop = activeCropName
                fStat.lastCropName = activeCropName
                fStat.cropVolumes = fStat.cropVolumes or {}
                fStat.cropVolumes[activeCropName] = (fStat.cropVolumes[activeCropName] or 0) + liters
            end
            if speedKmh and speedKmh > 0.5 then
                fStat.avgSpeedSum = (fStat.avgSpeedSum or 0) + speedKmh
                fStat.avgSpeedCount = (fStat.avgSpeedCount or 0) + 1
            end
            if loadRatio and loadRatio > 0.05 then
                fStat.avgLoadSum = (fStat.avgLoadSum or 0) + loadRatio
                fStat.avgLoadCount = (fStat.avgLoadCount or 0) + 1
            end
        end
    end

    -- Precision Telemetry Sampling for Yield & Loss Map (O(1) ring buffer per field)
    if fieldId > 0 and combine.rootNode then
        farm.fieldHeatmaps = farm.fieldHeatmaps or {}
        farm.fieldHeatmaps[fieldId] = farm.fieldHeatmaps[fieldId] or { points = {}, head = 1, maxPoints = 800, sampleTimer = 0 }
        local hm = farm.fieldHeatmaps[fieldId]
        hm.sampleTimer = (hm.sampleTimer or 0) + dt
        if hm.sampleTimer >= 1500 then
            hm.sampleTimer = 0
            local wx, _, wz = getWorldTranslation(combine.rootNode)
            local yld = (combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator and combine.spec_rhm_Combine.loadCalculator.currentYield) or 0
            hm.points[hm.head] = {
                x = math.floor(wx * 10) * 0.1,
                z = math.floor(wz * 10) * 0.1,
                yield = math.floor(yld * 10) * 0.1,
                loss = math.floor(totalLossPct * 10) * 0.1
            }
            hm.head = (hm.head % (hm.maxPoints or 800)) + 1
        end
    end

    local pending = self:getPendingFarmSync(farmId)
    pending.combineTrips[machineKey] = mTrip
    pending.fleetStats[machineKey] = fleetEntry
    pending.yearlyStats[currentYear] = yStat
    if fieldId ~= 0 then pending.fieldStats[fieldId] = farm.fieldStats[fieldId] end
    if updateFarmTrip then pending.currentTrip = trip end
end

-- Fleet cleanup must also run on dedicated servers, which have no Fleet menu.
function RHM_HarvestTracker:onVehiclesChanged()
    self.needsFleetPrune = true
end

---Periodic update on server to broadcast stats
function RHM_HarvestTracker:update(dt)
    if not g_currentMission:getIsServer() then return end

    if self.needsFleetPrune then
        self.needsFleetPrune = false
        for farmId in pairs(self.farms) do self:pruneMissionFleetStats(farmId) end
    end
    self.timeSinceLastSync = self.timeSinceLastSync + dt
    if self.timeSinceLastSync >= self.syncInterval then
        if self.isDirty then
            self:broadcastUpdates()
            self.isDirty = false
        end
        self.timeSinceLastSync = 0
    end
end

---Archives the current active trip into season history and clears trip metrics
function RHM_HarvestTracker:archiveTripToHistory(farmId)
    local farm = self:getFarmData(farmId)
    local trip = farm.currentTrip
    local record = nil

    local isGhostTrip = (trip.fieldId ~= nil and trip.fieldId > 0 and not trip.isContract and RHM_HarvestTracker.isGhostNonFieldId(trip.fieldId, farmId))
    if not isGhostTrip and ((trip.harvestedLiters or 0) >= 250 or (trip.harvestedAreaHa or 0) >= 0.04) then
        local currentYear = 1
        if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
            currentYear = g_currentMission.environment.currentYear
        end

        farm.yearlyStats = farm.yearlyStats or {}
        if not farm.yearlyStats[currentYear] then
            farm.yearlyStats[currentYear] = {
                year = currentYear,
                harvestedLiters = 0,
                harvestedMassKg = 0,
                harvestedAreaHa = 0,
                lostLiters = 0,
                lossMoney = 0,
                fuelUsedL = 0,
                sessionDuration = 0,
                avgSpeedSum = 0,
                avgSpeedCount = 0,
                avgLoadSum = 0,
                avgLoadCount = 0,
                fieldOperations = 0,
                reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                cropVolumes = {}
            }
        end
        farm.yearlyStats[currentYear].fieldOperations = (farm.yearlyStats[currentYear].fieldOperations or 0) + 1

        local totalBio = trip.harvestedLiters + trip.lostLiters
        local lossPct = (totalBio > 0) and ((trip.lostLiters / totalBio) * 100.0) or 0

        local fStat = trip.fieldId and trip.fieldId > 0 and farm.fieldStats and farm.fieldStats[trip.fieldId]
        local actualYear = (fStat and fStat.lastYear) or currentYear

        record = {
            year = actualYear,
            fieldId = trip.fieldId,
            isContract = (trip.isContract == true),
            cropName = trip.cropName,
            harvested = trip.harvestedLiters,
            harvestedMassKg = trip.harvestedMassKg or 0,
            lost = trip.lostLiters,
            lossMoney = trip.lossMoney,
            fuelUsed = trip.fuelUsedL or 0,
            sessionDuration = trip.sessionDuration or 0,
            areaHa = trip.harvestedAreaHa,
            qualityImpSum = trip.qualityImpSum or 0,
            qualityCrkSum = trip.qualityCrkSum or 0,
            qualityVolL = trip.qualityVolL or 0,
            qualityWetExSum = trip.qualityWetExSum or 0,
            efficiencyRank = trip.efficiencyRank,
            dominantReason = RHM_HarvestTracker.getDominantLossFactor(trip.reasons),
            timestamp = (getDate and getDate("%Y-%m-%d %H:%M:%S")) or (g_currentMission and g_currentMission.time) or 0
        }
        insertOrMergeSeasonHistory(farm, record)
    end

    -- Reset trip odometer
    farm.currentTrip = {
        fieldId = trip.fieldId,
        cropName = trip.cropName,
        fillTypeIndex = trip.fillTypeIndex,
        harvestedLiters = 0,
        harvestedMassKg = 0,
        harvestedAreaHa = 0,
        lostLiters = 0,
        lossMoney = 0,
        fuelUsedL = 0,
        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
        sessionDuration = 0,
        avgSpeedSum = 0,
        avgSpeedCount = 0,
        avgLoadSum = 0,
        avgLoadCount = 0,
        qualityImpSum = 0,
        qualityCrkSum = 0,
        qualityVolL = 0,
        qualityWetExSum = 0,
        efficiencyRank = RHM_HarvestTracker.RANK_A,
        isActive = false
    }
    local pending = self:getPendingFarmSync(farmId)
    pending.currentTrip = farm.currentTrip
    pending.seasonHistory = farm.seasonHistory
    if record then
        local year = (g_currentMission.environment and g_currentMission.environment.currentYear) or 1
        pending.yearlyStats[year] = farm.yearlyStats[year]
        if farm.fieldStats and farm.fieldStats[record.fieldId] then
            pending.fieldStats[record.fieldId] = farm.fieldStats[record.fieldId]
        end
    end
    return record or true
end

---EN: Archives a specific combine's trip to season history and resets its odometer
---UA: Архівує сесію конкретного комбайна в історію сезону та скидає його одометр
function RHM_HarvestTracker:archiveAndResetCombineTrip(farmId, machineKey, combine)
    if not farmId or not machineKey then return false end
    local farm = self:getFarmData(farmId)
    local mTrip = farm.combineTrips and farm.combineTrips[machineKey]
    local record
    if not mTrip then return false end

    -- Archive only if there is meaningful harvest data (>= 250 L or >= 0.04 ha) on a real field/custom plot
    local isGhostTrip = (mTrip.fieldId ~= nil and mTrip.fieldId > 0 and not mTrip.isContract and RHM_HarvestTracker.isGhostNonFieldId(mTrip.fieldId, farmId))
    if not isGhostTrip and ((mTrip.harvestedLiters and mTrip.harvestedLiters >= 250) or (mTrip.harvestedAreaHa and mTrip.harvestedAreaHa >= 0.04)) then
        local currentYear = 1
        if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
            currentYear = g_currentMission.environment.currentYear
        end

        farm.yearlyStats = farm.yearlyStats or {}
        if not farm.yearlyStats[currentYear] then
            farm.yearlyStats[currentYear] = {
                year = currentYear,
                harvestedLiters = 0,
                harvestedMassKg = 0,
                harvestedAreaHa = 0,
                lostLiters = 0,
                lossMoney = 0,
                fuelUsedL = 0,
                sessionDuration = 0,
                avgSpeedSum = 0,
                avgSpeedCount = 0,
                avgLoadSum = 0,
                avgLoadCount = 0,
                fieldOperations = 0,
                reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                cropVolumes = {}
            }
        end
        farm.yearlyStats[currentYear].fieldOperations = (farm.yearlyStats[currentYear].fieldOperations or 0) + 1

        local totalBio = (mTrip.harvestedLiters or 0) + (mTrip.lostLiters or 0)
        local lossPct = (totalBio > 0) and (((mTrip.lostLiters or 0) / totalBio) * 100.0) or 0
        local fStat = mTrip.fieldId and mTrip.fieldId > 0 and farm.fieldStats and farm.fieldStats[mTrip.fieldId]
        local actualYear = (fStat and fStat.lastYear) or mTrip.lastYear or currentYear

        local fInfoArch = farm.fleetStats and farm.fleetStats[machineKey]
        local rawArchName = (fInfoArch and fInfoArch.name and fInfoArch.name ~= "" and fInfoArch.name)
            or (combine and ((combine.getFullName and combine:getFullName()) or (combine.getName and combine:getName())))
            or machineKey
        local cleanArchName = RHM_HarvestTracker.stripHelperSuffix(rawArchName)

        record = {
            year = actualYear,
            fieldId = mTrip.fieldId or 0,
            isContract = (mTrip.isContract == true),
            cropName = mTrip.cropName or "UNKNOWN",
            harvested = mTrip.harvestedLiters or 0,
            harvestedMassKg = mTrip.harvestedMassKg or 0,
            lost = mTrip.lostLiters or 0,
            lossMoney = mTrip.lossMoney or 0,
            fuelUsed = mTrip.fuelUsedL or 0,
            sessionDuration = mTrip.sessionDuration or 0,
            areaHa = mTrip.harvestedAreaHa or 0,
            qualityImpSum = mTrip.qualityImpSum or 0,
            qualityCrkSum = mTrip.qualityCrkSum or 0,
            qualityVolL = mTrip.qualityVolL or 0,
            qualityWetExSum = mTrip.qualityWetExSum or 0,
            efficiencyRank = mTrip.efficiencyRank or "A",
            dominantReason = RHM_HarvestTracker.getDominantLossFactor(mTrip.reasons),
            machineName = cleanArchName,
            machineKey = machineKey or "",
            timestamp = (getDate and getDate("%Y-%m-%d %H:%M:%S")) or (g_currentMission and g_currentMission.time) or 0
        }
        table.insert(farm.seasonHistory, 1, record)
        if #farm.seasonHistory > 50 then
            table.remove(farm.seasonHistory)
        end

        local targetFid = (mTrip.fieldId and mTrip.fieldId > 0 and self.getMasterFieldId and self:getMasterFieldId(farmId, mTrip.fieldId)) or mTrip.fieldId
        if targetFid and targetFid ~= 0 and farm.fieldStats and farm.fieldStats[targetFid] then
            local fStat = farm.fieldStats[targetFid]
            if RHM_HarvestTracker.isStrawCropName(mTrip.cropName) then
                if fStat.strawStats then
                    fStat.strawStats.operationsCount = (fStat.strawStats.operationsCount or 0) + 1
                end
            else
                fStat.operationsCount = (fStat.operationsCount or 0) + 1
            end
        end

        rhm_log(string.format("RHM [Tracker]: Auto-archived field session for %s: field=%d, contract=%s, crop=%s, harvest=%.0f L, area=%.2f ha",
            tostring(record.machineName), record.fieldId, tostring(record.isContract), tostring(record.cropName), record.harvested, record.areaHa))
    end

    self:markDataDirty()

    -- Reset per-machine trip record
    mTrip.harvestedLiters = 0
    mTrip.harvestedMassKg = 0
    mTrip.harvestedAreaHa = 0
    mTrip.lostLiters = 0
    mTrip.lossMoney = 0
    mTrip.fuelUsedL = 0
    mTrip.sessionDuration = 0
    mTrip.avgSpeedSum = 0
    mTrip.avgSpeedCount = 0
    mTrip.avgLoadSum = 0
    mTrip.avgLoadCount = 0
    mTrip.qualityImpSum = 0
    mTrip.qualityCrkSum = 0
    mTrip.qualityVolL = 0
    mTrip.qualityWetExSum = 0
    mTrip.efficiencyRank = RHM_HarvestTracker.RANK_A
    mTrip.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
    mTrip.isActive = false
    mTrip.fieldId = 0
    mTrip.isContract = false
    mTrip.cropName = "--"
    mTrip.fillTypeIndex = FillType.UNKNOWN

    if combine and combine.spec_rhm_Combine then
        combine.spec_rhm_Combine.trip = mTrip
        combine.spec_rhm_Combine.fieldDepartureTimer = 0
        combine.spec_rhm_Combine._rhmTimeOutsideField = 0
        combine.spec_rhm_Combine._rhmTimeSinceLastHarvest = 0
        combine.spec_rhm_Combine._rhmCutterWasDisengaged = false
    end

    -- If farm.currentTrip belongs to this machine or this field operation, also reset farm.currentTrip
    if farm.currentTrip and (farm.currentTrip.lastMachineKey == nil or farm.currentTrip.lastMachineKey == machineKey) then
        farm.currentTrip.harvestedLiters = 0
        farm.currentTrip.harvestedMassKg = 0
        farm.currentTrip.harvestedAreaHa = 0
        farm.currentTrip.lostLiters = 0
        farm.currentTrip.lossMoney = 0
        farm.currentTrip.fuelUsedL = 0
        farm.currentTrip.sessionDuration = 0
        farm.currentTrip.avgSpeedSum = 0
        farm.currentTrip.avgSpeedCount = 0
        farm.currentTrip.avgLoadSum = 0
        farm.currentTrip.avgLoadCount = 0
        farm.currentTrip.qualityImpSum = 0
        farm.currentTrip.qualityCrkSum = 0
        farm.currentTrip.qualityVolL = 0
        farm.currentTrip.qualityWetExSum = 0
        farm.currentTrip.efficiencyRank = RHM_HarvestTracker.RANK_A
        farm.currentTrip.reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
        farm.currentTrip.isActive = false
        farm.currentTrip.fieldId = 0
        farm.currentTrip.isContract = false
        farm.currentTrip.cropName = "--"
        farm.currentTrip.fillTypeIndex = FillType.UNKNOWN
        farm.currentTrip.lastMachineKey = nil
    end

    local pending = self:getPendingFarmSync(farmId)
    pending.currentTrip = farm.currentTrip
    pending.seasonHistory = farm.seasonHistory
    if record then
        local year = (g_currentMission.environment and g_currentMission.environment.currentYear) or 1
        pending.yearlyStats[year] = farm.yearlyStats[year]
        if farm.fieldStats and farm.fieldStats[record.fieldId] then
            pending.fieldStats[record.fieldId] = farm.fieldStats[record.fieldId]
        end
    end
    pending.combineTrips[machineKey] = mTrip
    return record or true
end

---EN: Returns list of available recorded years plus 'ALL' for multi-season navigation
---UA: Повертає список доступних років збору плюс 'ALL' для навігації по сезонах
function RHM_HarvestTracker:getAvailableYears(farmId)
    local farm = self:getFarmData(farmId)
    local yearsMap = {}
    local currentYear = 1
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
        currentYear = g_currentMission.environment.currentYear
    end
    yearsMap[currentYear] = true

    if farm.yearlyStats then
        for y, _ in pairs(farm.yearlyStats) do
            if type(y) == "number" then
                yearsMap[y] = true
            end
        end
    end

    if farm.seasonHistory then
        for _, rec in ipairs(farm.seasonHistory) do
            if rec.year and type(rec.year) == "number" then
                yearsMap[rec.year] = true
            end
        end
    end

    local yearsList = {}
    for y, _ in pairs(yearsMap) do
        table.insert(yearsList, y)
    end
    table.sort(yearsList)

    -- Append ALL-TIME as the final aggregation option
    table.insert(yearsList, "ALL")
    return yearsList
end

---EN: Returns comprehensive aggregate telemetry and financial summary for a specific year or all seasons
---UA: Повертає повний підсумок телеметрії, площ, намолоту та фінансів для обраного року або за весь час
function RHM_HarvestTracker:getSeasonSummary(farmId, targetYear)
    local farm = self:getFarmData(farmId)
    local isAllTime = (targetYear == "ALL" or targetYear == nil)

    local currentYear = 1
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
        currentYear = g_currentMission.environment.currentYear
    end

    local summary = {
        year = targetYear or "ALL",
        isAllTime = isAllTime,
        isCurrent = (not isAllTime and tonumber(targetYear) == currentYear),
        harvestedLiters = 0,
        harvestedMassKg = 0,
        harvestedAreaHa = 0,
        lostLiters = 0,
        lossMoney = 0,
        sessionDuration = 0,
        avgSpeedSum = 0,
        avgSpeedCount = 0,
        avgLoadSum = 0,
        avgLoadCount = 0,
        fieldOperations = 0,
        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
        cropVolumes = {}
    }

    local function mergeStat(stat)
        if not stat then return end
        summary.harvestedLiters = summary.harvestedLiters + (stat.harvestedLiters or 0)
        local statMass = stat.harvestedMassKg
        if (not statMass or statMass <= 0) and (stat.harvestedLiters or 0) > 0 then
            local fallbackDensity = 0.00075
            if stat.cropVolumes then
                local topVol = 0
                for cName, vol in pairs(stat.cropVolumes) do
                    if vol > topVol and RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter then
                        topVol = vol
                        fallbackDensity = RHM_UnitConverter.getCropDensityTonsPerLiter(cName)
                    end
                end
            end
            statMass = (stat.harvestedLiters or 0) * fallbackDensity * 1000.0
        end
        summary.harvestedMassKg = summary.harvestedMassKg + (statMass or 0)
        summary.harvestedAreaHa = summary.harvestedAreaHa + (stat.harvestedAreaHa or 0)
        summary.lostLiters = summary.lostLiters + (stat.lostLiters or 0)
        summary.lossMoney = summary.lossMoney + (stat.lossMoney or 0)
        summary.sessionDuration = summary.sessionDuration + (stat.sessionDuration or 0)
        summary.avgSpeedSum = summary.avgSpeedSum + (stat.avgSpeedSum or 0)
        summary.avgSpeedCount = summary.avgSpeedCount + (stat.avgSpeedCount or 0)
        summary.avgLoadSum = summary.avgLoadSum + (stat.avgLoadSum or 0)
        summary.avgLoadCount = summary.avgLoadCount + (stat.avgLoadCount or 0)
        summary.fieldOperations = summary.fieldOperations + (stat.fieldOperations or 0)

        if stat.reasons then
            summary.reasons.speed = summary.reasons.speed + (stat.reasons.speed or 0)
            summary.reasons.settings = summary.reasons.settings + (stat.reasons.settings or 0)
            summary.reasons.moisture = summary.reasons.moisture + (stat.reasons.moisture or 0)
            summary.reasons.wear = summary.reasons.wear + (stat.reasons.wear or 0)
            summary.reasons.slope = summary.reasons.slope + (stat.reasons.slope or 0)
        end

        if stat.cropVolumes then
            for cName, vol in pairs(stat.cropVolumes) do
                summary.cropVolumes[cName] = (summary.cropVolumes[cName] or 0) + vol
            end
        end
    end

    if isAllTime then
        if farm.yearlyStats then
            for _, stat in pairs(farm.yearlyStats) do
                mergeStat(stat)
            end
        end

        -- Legacy savegame bootstrap: if yearlyStats was empty, extract totals from seasonHistory
        if summary.harvestedLiters <= 0 and farm.seasonHistory and #farm.seasonHistory > 0 then
            for _, rec in ipairs(farm.seasonHistory) do
                local recDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and RHM_UnitConverter.getCropDensityTonsPerLiter(rec.cropName)) or 0.00075
                summary.harvestedLiters = summary.harvestedLiters + (rec.harvested or 0)
                summary.harvestedMassKg = summary.harvestedMassKg + ((rec.harvestedMassKg and rec.harvestedMassKg > 0) and rec.harvestedMassKg or ((rec.harvested or 0) * recDensity * 1000.0))
                summary.harvestedAreaHa = summary.harvestedAreaHa + (rec.areaHa or 0)
                summary.lostLiters = summary.lostLiters + (rec.lost or 0)
                summary.lossMoney = summary.lossMoney + (rec.lossMoney or 0)
                summary.fieldOperations = summary.fieldOperations + 1
                if rec.cropName and rec.cropName ~= "UNKNOWN" and rec.cropName ~= "--" then
                    summary.cropVolumes[rec.cropName] = (summary.cropVolumes[rec.cropName] or 0) + (rec.harvested or 0)
                end
            end
        end
    else
        local y = tonumber(targetYear) or 1
        if farm.yearlyStats and farm.yearlyStats[y] then
            mergeStat(farm.yearlyStats[y])
        end

        -- Legacy bootstrap or operation count verification from seasonHistory
        if farm.seasonHistory then
            local count = 0
            for _, rec in ipairs(farm.seasonHistory) do
                if rec.year == y then
                    count = count + 1
                    if not farm.yearlyStats or not farm.yearlyStats[y] then
                        local recDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and RHM_UnitConverter.getCropDensityTonsPerLiter(rec.cropName)) or 0.00075
                        summary.harvestedLiters = summary.harvestedLiters + (rec.harvested or 0)
                        summary.harvestedMassKg = summary.harvestedMassKg + ((rec.harvestedMassKg and rec.harvestedMassKg > 0) and rec.harvestedMassKg or ((rec.harvested or 0) * recDensity * 1000.0))
                        summary.harvestedAreaHa = summary.harvestedAreaHa + (rec.areaHa or 0)
                        summary.lostLiters = summary.lostLiters + (rec.lost or 0)
                        summary.lossMoney = summary.lossMoney + (rec.lossMoney or 0)
                        if rec.cropName and rec.cropName ~= "UNKNOWN" and rec.cropName ~= "--" then
                            summary.cropVolumes[rec.cropName] = (summary.cropVolumes[rec.cropName] or 0) + (rec.harvested or 0)
                        end
                    end
                end
            end
            if summary.fieldOperations == 0 or count > summary.fieldOperations then
                summary.fieldOperations = count
            end
        end
    end

    -- Derived calculated values
    local domDensity = 0.00075
    if RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and summary.cropVolumes then
        local topVol = 0
        for cName, vol in pairs(summary.cropVolumes) do
            if vol > topVol then
                topVol = vol
                domDensity = RHM_UnitConverter.getCropDensityTonsPerLiter(cName)
            end
        end
    end

    summary.harvestedTons = (summary.harvestedMassKg or 0) * 0.001
    if summary.harvestedTons <= 0 and summary.harvestedLiters > 0 then
        summary.harvestedTons = summary.harvestedLiters * domDensity
    end

    summary.lostTons = (summary.lostLiters or 0) * domDensity
    summary.avgYield = (summary.harvestedAreaHa > 0.01) and (summary.harvestedTons / summary.harvestedAreaHa) or 0

    local workHours = (summary.sessionDuration or 0) / 3600.0
    summary.throughput = (workHours > 0.01) and (summary.harvestedTons / workHours) or 0

    local totalBio = summary.harvestedLiters + summary.lostLiters
    summary.lossPct = (totalBio > 0) and ((summary.lostLiters / totalBio) * 100.0) or 0

    summary.efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(summary.lossPct)
    summary.dominantReason = RHM_HarvestTracker.getDominantLossFactor(summary.reasons)

    summary.avgSpeed = (summary.avgSpeedCount > 0) and (summary.avgSpeedSum / summary.avgSpeedCount) or 0
    summary.avgLoad = (summary.avgLoadCount > 0) and ((summary.avgLoadSum / summary.avgLoadCount) * 100.0) or 0

    -- Sort top crops by harvested volume
    local sortedCrops = {}
    for cName, vol in pairs(summary.cropVolumes) do
        table.insert(sortedCrops, { name = cName, liters = vol })
    end
    table.sort(sortedCrops, function(a, b) return a.liters > b.liters end)

    local cropTitles = {}
    for i = 1, math.min(#sortedCrops, 3) do
        local cName = sortedCrops[i].name
        local title = cName
        if g_fillTypeManager then
            local ft = g_fillTypeManager:getFillTypeByName(cName)
            if ft and ft.title and ft.title ~= "" then
                title = ft.title
            end
        end
        table.insert(cropTitles, title)
    end
    summary.topCropsText = (#cropTitles > 0) and table.concat(cropTitles, ", ") or "--"

    return summary
end

---EN: Resolves raw individual field nominal area in hectares (single parcel)
---UA: Визначає сиру площу однієї окремої ділянки в гектарах
function RHM_HarvestTracker.getSingleFieldNominalAreaHa(fieldId, field, fmlId)
    local aHa = 0
    local targetFmlId = fmlId

    local fObj = field
    if not fObj and fieldId and fieldId > 0 and g_fieldManager and g_fieldManager.getFieldById then
        fObj = g_fieldManager:getFieldById(fieldId)
    end
    if fObj then
        if fObj.areaHa and fObj.areaHa > 0 then
            aHa = fObj.areaHa
        elseif fObj.fieldArea and fObj.fieldArea > 0 then
            aHa = (fObj.fieldArea > 100) and (fObj.fieldArea / 10000.0) or fObj.fieldArea
        elseif fObj.areaInHa and fObj.areaInHa > 0 then
            aHa = fObj.areaInHa
        elseif fObj.area and fObj.area > 0 then
            aHa = (fObj.area > 100) and (fObj.area / 10000.0) or fObj.area
        elseif fObj.getArea then
            local a = fObj:getArea() or 0
            aHa = (a > 100) and (a / 10000.0) or a
        end

        if not targetFmlId or targetFmlId <= 0 then
            if fObj.farmlandId and fObj.farmlandId > 0 then
                targetFmlId = fObj.farmlandId
            elseif fObj.farmlandIndex and fObj.farmlandIndex > 0 then
                targetFmlId = fObj.farmlandIndex
            elseif fObj.farmland and type(fObj.farmland) == "table" and fObj.farmland.id then
                targetFmlId = fObj.farmland.id
            elseif g_farmlandManager then
                if fObj.fieldPositionX and fObj.fieldPositionZ then
                    targetFmlId = g_farmlandManager:getFarmlandIdAtWorldPosition(fObj.fieldPositionX, fObj.fieldPositionZ)
                elseif fObj.posX and fObj.posZ then
                    targetFmlId = g_farmlandManager:getFarmlandIdAtWorldPosition(fObj.posX, fObj.posZ)
                elseif fObj.rootNode and fObj.rootNode ~= 0 and entityExists(fObj.rootNode) then
                    local wx, _, wz = getWorldTranslation(fObj.rootNode)
                    targetFmlId = g_farmlandManager:getFarmlandIdAtWorldPosition(wx, wz)
                end
            end
        end
    end

    if (not targetFmlId or targetFmlId <= 0) and fieldId and fieldId > 0 then
        targetFmlId = fieldId
    end

    if aHa <= 0 and g_farmlandManager then
        local fl = nil
        if g_farmlandManager.getFarmlandById and targetFmlId and targetFmlId > 0 then
            fl = g_farmlandManager:getFarmlandById(targetFmlId)
        end
        if not fl and g_farmlandManager.farmlands and targetFmlId and targetFmlId > 0 then
            fl = g_farmlandManager.farmlands[targetFmlId]
        end

        if fl then
            if fl.field and fl.field.areaHa and fl.field.areaHa > 0 then
                aHa = fl.field.areaHa
            elseif fl.totalFieldArea and fl.totalFieldArea > 0 then
                aHa = (fl.totalFieldArea > 100) and (fl.totalFieldArea / 10000.0) or fl.totalFieldArea
            elseif fl.areaInHa and fl.areaInHa > 0 then
                aHa = fl.areaInHa
            elseif fl.totalArea and fl.totalArea > 0 then
                aHa = (fl.totalArea > 100) and (fl.totalArea / 10000.0) or fl.totalArea
            elseif fl.area and fl.area > 0 then
                aHa = (fl.area > 100) and (fl.area / 10000.0) or fl.area
            end
        end

        if aHa <= 0 and targetFmlId and targetFmlId > 0 and g_farmlandManager.getFarmlandArea then
            local areaFromMethod = g_farmlandManager:getFarmlandArea(targetFmlId) or 0
            if areaFromMethod > 0 then
                aHa = (areaFromMethod > 100) and (areaFromMethod / 10000.0) or areaFromMethod
            end
        end

        if aHa <= 0 and fieldId and fieldId > 0 and g_farmlandManager.farmlands then
            for _, flItem in pairs(g_farmlandManager.farmlands) do
                if flItem.field and (flItem.field.fieldId == fieldId or flItem.field.id == fieldId or flItem.id == fieldId) then
                    if flItem.field.areaHa and flItem.field.areaHa > 0 then
                        aHa = flItem.field.areaHa
                        break
                    elseif flItem.totalFieldArea and flItem.totalFieldArea > 0 then
                        aHa = (flItem.totalFieldArea > 100) and (flItem.totalFieldArea / 10000.0) or flItem.totalFieldArea
                        break
                    end
                end
            end
        end
    end

    return aHa or 0
end

---EN: Resolves authentic nominal field area in hectares (aggregated if part of a merged cluster)
---UA: Визначає номінальну площу поля в гектарах (об'єднану якщо це частина кластера)
function RHM_HarvestTracker.getFieldNominalAreaHa(fieldId, field, fmlId, farmId, cropName)
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local fId = farmId or 1
    if farmId == nil and g_currentMission and g_currentMission.getFarmId then
        local activeFid = g_currentMission:getFarmId()
        if activeFid and activeFid > 0 and activeFid ~= FarmManager.SPECTATOR_FARM_ID then
            fId = activeFid
        end
    end

    if tracker and fieldId ~= nil and fieldId ~= 0 then
        local masterId = (fieldId > 0) and tracker:getMasterFieldId(fId, fieldId) or fieldId
        local farm = tracker:getFarmData(fId)
        local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
        local scanned = (farm and farm.scannedFields and farm.scannedFields[masterId])
                     or (scanner and scanner.getClientComponentByFieldId and scanner:getClientComponentByFieldId(fId, masterId))

        if scanned ~= nil then
            if cropName and cropName ~= "" and cropName ~= "--" and cropName ~= "UNKNOWN" and scanned.crops then
                local cKey = string.upper(tostring(cropName))
                if scanned.crops[cKey] and (scanned.crops[cKey].totalAreaHa or 0) > 0.01 then
                    return scanned.crops[cKey].totalAreaHa
                end
            end
            if (scanned.realAreaHa or 0) > 0.01 then
                return scanned.realAreaHa
            end
        end

        if masterId > 0 and farm and farm.fieldClusters and farm.fieldClusters[masterId] and (farm.fieldClusters[masterId].realAreaHa or 0) > 0.01 then
            return farm.fieldClusters[masterId].realAreaHa
        end

        local members = (masterId > 0) and tracker:getClusterMembers(fId, masterId) or nil
        if members and #members > 1 then
            local totalClusterArea = 0
            for _, mId in ipairs(members) do
                totalClusterArea = totalClusterArea + RHM_HarvestTracker.getSingleFieldNominalAreaHa(mId, nil, nil)
            end
            if totalClusterArea > 0 then
                return totalClusterArea
            end
        end
    end

    return RHM_HarvestTracker.getSingleFieldNominalAreaHa(fieldId, field, fmlId)
end

---EN: Queries all farm fields (both owned land and active/completed contract fields) with production metrics.
---UA: Отримує повний список полів ферми (власні угіддя та контрактні роботи) з метриками врожайності.
---@param farmId number
---@return table fieldList
function RHM_HarvestTracker:getFarmFields(farmId)
    local farm = self:getFarmData(farmId)
    local result = {}
    local seen = {}

    -- 1. Query owned farmlands from FarmlandManager
    local ownedFarmlands = {}
    if g_farmlandManager then
        if g_farmlandManager.getOwnedFarmlandIdsByFarmId then
            local ids = g_farmlandManager:getOwnedFarmlandIdsByFarmId(farmId)
            if ids then
                for _, id in pairs(ids) do
                    if type(id) == "number" and id > 0 then
                        ownedFarmlands[id] = true
                    end
                end
            end
        end
        if g_farmlandManager.farmlands then
            for fmlId, fml in pairs(g_farmlandManager.farmlands) do
                local owner = fml.ownerFarmId
                if (not owner or owner == 0) and g_farmlandManager.getFarmlandOwner then
                    owner = g_farmlandManager:getFarmlandOwner(fmlId)
                end
                if owner == farmId then
                    ownedFarmlands[fmlId] = true
                end
            end
        end
        if next(ownedFarmlands) == nil and g_farmlandManager.getFarmlandOwner then
            for fmlId = 1, 255 do
                if g_farmlandManager:getFarmlandOwner(fmlId) == farmId then
                    ownedFarmlands[fmlId] = true
                end
            end
        end
    end

    -- Helper to resolve farmland ID for any field object
    local resolveFarmlandId = RHM_HarvestTracker.resolveFarmlandId

    -- Helper to calculate nominal area in hectares
    local function resolveFieldAreaHa(field, fmlId)
        return RHM_HarvestTracker.getSingleFieldNominalAreaHa(nil, field, fmlId)
    end

    -- 2. Query fields from game engine FieldManager
    local fieldList = nil
    if g_fieldManager then
        if g_fieldManager.getFields then
            fieldList = g_fieldManager:getFields()
        end
        if not fieldList or (type(fieldList) == "table" and next(fieldList) == nil) then
            fieldList = g_fieldManager.fields or g_fieldManager.fieldList or g_fieldManager.idToField
        end
        if not fieldList or (type(fieldList) == "table" and next(fieldList) == nil) then
            if g_fieldManager.getFieldById then
                fieldList = {}
                for id = 1, 255 do
                    local f = g_fieldManager:getFieldById(id)
                    if f then
                        table.insert(fieldList, f)
                    end
                end
            end
        end
    end

    if fieldList then
        for _, field in pairs(fieldList) do
            local fid = (field.getId and field:getId()) or field.fieldId or field.id
            if fid and fid > 0 then
                local fmlId = resolveFarmlandId(field)
                local isOwned = (fmlId > 0 and ownedFarmlands[fmlId] == true)
                             or (fmlId > 0 and g_farmlandManager and g_farmlandManager.getFarmlandOwner and g_farmlandManager:getFarmlandOwner(fmlId) == farmId)

                if isOwned then
                    seen[fid] = true
                    local areaHa = resolveFieldAreaHa(field, fmlId)
                    local fStat = farm.fieldStats and farm.fieldStats[fid]

                    local totalHArea = (fStat and fStat.harvestedAreaHa) or 0
                    local totalHLiters = (fStat and fStat.harvestedLiters) or 0
                    local totalHMass = (fStat and fStat.harvestedMassKg) or 0
                    local totalLostL = (fStat and fStat.lostLiters) or 0
                    local totalMoney = (fStat and fStat.lossMoney) or 0
                    local totalDuration = (fStat and fStat.sessionDuration) or 0

                    -- Merge live active trip if currently harvesting this field
                    local curTrip = farm.currentTrip
                    if not fStat or ((fStat.harvestedLiters or 0) <= 0 and (fStat.harvestedAreaHa or 0) <= 0) then
                        if curTrip and (curTrip.fieldId == fid or (self.getMasterFieldId and self:getMasterFieldId(farmId, curTrip.fieldId) == fid)) then
                            totalHArea = curTrip.harvestedAreaHa or 0
                            totalHLiters = curTrip.harvestedLiters or 0
                            totalHMass = curTrip.harvestedMassKg or 0
                            totalLostL = curTrip.lostLiters or 0
                            totalMoney = curTrip.lossMoney or 0
                            totalDuration = curTrip.sessionDuration or 0
                        end
                    end

                    -- EN: Filter out stray boundary clips (< 0.04 ha AND < 250 L) so headland turns never fabricate false harvest sessions
                    -- UA: Відсікаємо випадкові зачіпання меж (< 0.04 га ТА < 250 л) щоб розвороти не створювали хибних записів
                    local isSignificantHarvest = (totalHArea >= 0.04) or (totalHLiters >= 250)
                    if not isSignificantHarvest then
                        totalHArea = 0
                        totalHLiters = 0
                        totalHMass = 0
                        totalLostL = 0
                        totalMoney = 0
                        totalDuration = 0
                    end

                    local cropName = (isSignificantHarvest and fStat and (fStat.lastCropName or fStat.lastCrop)) or "--"
                    if (cropName == "--" or cropName == "UNKNOWN") and isSignificantHarvest and curTrip and (curTrip.fieldId == fid or (self.getMasterFieldId and self:getMasterFieldId(farmId,
                        curTrip.fieldId) == fid)) and curTrip.cropName and curTrip.cropName ~= "--" and curTrip.cropName ~= "UNKNOWN" then
                        cropName = curTrip.cropName
                    end

                    local fReasons = (fStat and fStat.reasons) or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                    local ops = (fStat and fStat.operationsCount) or 0
                    if ops == 0 and (totalHLiters > 50 or totalHArea > 0.01) then
                        ops = 1
                    end

                    table.insert(result, {
                        fieldId = fid,
                        isOwned = true,
                        isContract = false,
                        nominalAreaHa = areaHa,
                        harvestedAreaHa = totalHArea,
                        harvestedLiters = totalHLiters,
                        harvestedMassKg = totalHMass,
                        lostLiters = totalLostL,
                        lossMoney = totalMoney,
                        fuelUsedL = (fStat and fStat.fuelUsedL) or 0,
                        sessionDuration = totalDuration,
                        qualityImpSum = (fStat and fStat.qualityImpSum) or 0,
                        qualityCrkSum = (fStat and fStat.qualityCrkSum) or 0,
                        qualityVolL = (fStat and fStat.qualityVolL) or 0,
                        qualityWetExSum = (fStat and fStat.qualityWetExSum) or 0,
                        lastCrop = cropName,
                        cropVolumes = (fStat and fStat.cropVolumes) or {},
                        operationsCount = ops,
                        lastYear = (fStat and fStat.lastYear) or 1,
                        reasons = fReasons
                    })
                end
            end
        end
    end

    -- 3. Any owned farmland that wasn't matched to an engine field object (e.g. bought parcels, custom plots)
    for fmlId, _ in pairs(ownedFarmlands) do
        local fmlObj = g_farmlandManager and ((g_farmlandManager.getFarmlandById and g_farmlandManager:getFarmlandById(fmlId))
                    or (g_farmlandManager.farmlands and g_farmlandManager.farmlands[fmlId]))
        if not seen[fmlId] and not (fmlObj ~= nil and fmlObj.showOnFarmlandsScreen == false) then
            local fStat = farm.fieldStats and farm.fieldStats[fmlId]
            local totalHLiters = (fStat and fStat.harvestedLiters) or 0
            local totalHArea = (fStat and fStat.harvestedAreaHa) or 0
            local totalHMass = (fStat and fStat.harvestedMassKg) or 0
            local totalLostL = (fStat and fStat.lostLiters) or 0
            local totalMoney = (fStat and fStat.lossMoney) or 0
            local totalDuration = (fStat and fStat.sessionDuration) or 0

            local curTrip = farm.currentTrip
            if not fStat or ((fStat.harvestedLiters or 0) <= 0 and (fStat.harvestedAreaHa or 0) <= 0) then
                if curTrip and (curTrip.fieldId == fmlId or (self.getMasterFieldId and self:getMasterFieldId(farmId, curTrip.fieldId) == fmlId)) then
                    totalHArea = curTrip.harvestedAreaHa or 0
                    totalHLiters = curTrip.harvestedLiters or 0
                    totalHMass = curTrip.harvestedMassKg or 0
                    totalLostL = curTrip.lostLiters or 0
                    totalMoney = curTrip.lossMoney or 0
                    totalDuration = curTrip.sessionDuration or 0
                end
            end

            -- Filter out stray boundary clips on unmapped farmlands
            local isSignificantHarvest = (totalHArea >= 0.04) or (totalHLiters >= 250)
            if not isSignificantHarvest then
                totalHArea = 0
                totalHLiters = 0
                totalHMass = 0
                totalLostL = 0
                totalMoney = 0
                totalDuration = 0
            end

            -- Include if parcel belongs to an active cluster, or player actively harvested a custom plot on this parcel!
            local isClustered = (farm.fieldClusterMembers and farm.fieldClusterMembers[fmlId] ~= nil) or (farm.fieldClusters and farm.fieldClusters[fmlId] ~= nil)
            if isClustered or isSignificantHarvest then
                seen[fmlId] = true
                local areaHa = resolveFieldAreaHa(nil, fmlId)

                local cropName = (isSignificantHarvest and fStat and (fStat.lastCropName or fStat.lastCrop)) or "--"
                if cropName == "--" and isSignificantHarvest and farm.currentTrip and farm.currentTrip.fieldId == fmlId and farm.currentTrip.cropName and farm.currentTrip.cropName ~= "--" and
                    farm.currentTrip.cropName ~= "UNKNOWN" then
                    cropName = farm.currentTrip.cropName
                end

                local fReasons = (fStat and fStat.reasons) or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                local ops = (fStat and fStat.operationsCount) or 0
                if ops == 0 and (totalHLiters > 50 or totalHArea > 0.01) then
                    ops = 1
                end

                table.insert(result, {
                    fieldId = fmlId,
                    isOwned = true,
                    isContract = false,
                    nominalAreaHa = areaHa,
                    harvestedAreaHa = totalHArea,
                    harvestedLiters = totalHLiters,
                    harvestedMassKg = totalHMass,
                    lostLiters = totalLostL,
                    lossMoney = totalMoney,
                    fuelUsedL = (fStat and fStat.fuelUsedL) or 0,
                    sessionDuration = totalDuration,
                    qualityImpSum = (fStat and fStat.qualityImpSum) or 0,
                    qualityCrkSum = (fStat and fStat.qualityCrkSum) or 0,
                    qualityVolL = (fStat and fStat.qualityVolL) or 0,
                    qualityWetExSum = (fStat and fStat.qualityWetExSum) or 0,
                    lastCrop = cropName,
                    cropVolumes = (fStat and fStat.cropVolumes) or {},
                    operationsCount = ops,
                    lastYear = (fStat and fStat.lastYear) or 1,
                    reasons = fReasons
                })
            end
        end
    end

    -- 4. Add recorded fields from fieldStats that are contract missions or recorded external field operations
    if farm.fieldStats then
        local toRemove = nil
        for fid, fStat in pairs(farm.fieldStats) do
            if not seen[fid] then
                local totalHLiters = (fStat.harvestedLiters or 0)
                local totalHArea = (fStat.harvestedAreaHa or 0)
                local totalHMass = (fStat.harvestedMassKg or 0)
                local totalLostL = (fStat.lostLiters or 0)
                local totalMoney = (fStat.lossMoney or 0)
                local totalDuration = (fStat.sessionDuration or 0)
                local ownedByFarm = RHM_HarvestTracker.isFieldOwnedByFarm(fid, farmId)
                local isNowContract = RHM_HarvestTracker.isContractField(fid, farmId)
                local isContract = (fStat.isContract == true) or isNowContract or (ownedByFarm == false)
                local isOwned = (ownedByFarm == true) and (not isContract)
                local isGhost = (not isContract) and RHM_HarvestTracker.isGhostNonFieldId(fid, farmId)

                -- Filter out non-field road/verge ghosts and stray accidental cuts (< 0.04 ha AND < 250 L)
                local hasStrawSig = fStat.strawStats and ((fStat.strawStats.harvestedAreaHa or 0) >= 0.04 or (fStat.strawStats.harvestedLiters or 0) >= 250)
                if not isGhost and (isContract or totalHArea >= 0.04 or totalHLiters >= 250 or hasStrawSig) then
                    seen[fid] = true

                    local cropName = (fStat.lastCropName or fStat.lastCrop) or "--"
                    if cropName == "--" and farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.cropName and farm.currentTrip.cropName ~= "--" and
                        farm.currentTrip.cropName ~= "UNKNOWN" then
                        cropName = farm.currentTrip.cropName
                    end

                    local fReasons = fStat.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }

                    -- Resolve authentic nominal area for contract/external field from fieldManager!
                    local areaHa = 0
                    if g_fieldManager and g_fieldManager.getFieldById then
                        local fObj = g_fieldManager:getFieldById(fid)
                        if fObj then
                            areaHa = resolveFieldAreaHa(fObj, nil)
                        end
                    end
                    if areaHa <= 0 then
                        areaHa = fStat.harvestedAreaHa or 0
                    end

                    local ops = fStat.operationsCount or 0
                    if ops == 0 and (totalHLiters > 50 or totalHArea > 0.01) then
                        ops = 1
                    end

                    table.insert(result, {
                        fieldId = fid,
                        isOwned = isOwned,
                        isContract = isContract,
                        nominalAreaHa = areaHa,
                        harvestedAreaHa = totalHArea,
                        harvestedLiters = totalHLiters,
                        harvestedMassKg = totalHMass,
                        lostLiters = totalLostL,
                        lossMoney = totalMoney,
                        fuelUsedL = fStat.fuelUsedL or 0,
                        sessionDuration = totalDuration,
                        qualityImpSum = fStat.qualityImpSum or 0,
                        qualityCrkSum = fStat.qualityCrkSum or 0,
                        qualityVolL = fStat.qualityVolL or 0,
                        qualityWetExSum = fStat.qualityWetExSum or 0,
                        lastCrop = cropName,
                        cropVolumes = fStat.cropVolumes or {},
                        operationsCount = ops,
                        lastYear = fStat.lastYear or 1,
                        reasons = fReasons
                    })
                else
                    toRemove = toRemove or {}
                    table.insert(toRemove, fid)
                end
            end
        end
        if toRemove then
            for _, fid in ipairs(toRemove) do
                farm.fieldStats[fid] = nil
            end
        end
    end

    -- 5. Add active running contract fields from missionManager if any
    local mm = g_missionManager or (g_currentMission and g_currentMission.missionManager)
    local missions = nil
    if mm then
        if mm.getActiveMissions then
            missions = mm:getActiveMissions()
        elseif mm.getMissions then
            missions = mm:getMissions()
        elseif mm.missions then
            missions = mm.missions
        end
    end
    if missions then
        for _, mission in pairs(missions) do
            local status = mission and mission.status
            local isRunning = (MissionStatus ~= nil and status == MissionStatus.RUNNING) or (status == 2)
            if mission and isRunning and mission.farmId == farmId then
                local fid = (mission.field and ((mission.field.getId and mission.field:getId()) or mission.field.fieldId or mission.field.id)) or mission.fieldId or 0
                if fid > 0 and not seen[fid] then
                    seen[fid] = true
                    local liveHarvL = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.harvestedLiters) or 0
                    local liveHarvMass = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.harvestedMassKg) or 0
                    local liveAreaHa = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.harvestedAreaHa) or 0
                    local liveLostL = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.lostLiters) or 0
                    local liveMoney = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.lossMoney) or 0
                    local liveDuration = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.sessionDuration) or 0

                    local cropName = "--"
                    if mission.fillType and g_fillTypeManager then
                        local ft = g_fillTypeManager:getFillTypeByIndex(mission.fillType)
                        if ft and ft.name then cropName = ft.name end
                    end
                    if cropName == "--" and mission.fruitType and g_fruitTypeManager and g_fruitTypeManager.getFillTypeIndexByFruitTypeIndex and g_fillTypeManager then
                        local ftIdx = g_fruitTypeManager:getFillTypeIndexByFruitTypeIndex(mission.fruitType)
                        local ft = ftIdx and g_fillTypeManager:getFillTypeByIndex(ftIdx)
                        if ft and ft.name then cropName = ft.name end
                    end
                    if cropName == "--" and farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.cropName and farm.currentTrip.cropName ~= "--" and
                        farm.currentTrip.cropName ~= "UNKNOWN" then
                        cropName = farm.currentTrip.cropName
                    end

                    local liveReasons = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.reasons) or nil
                    local fReasons = {
                        speed = (liveReasons and liveReasons.speed) or 0,
                        settings = (liveReasons and liveReasons.settings) or 0,
                        moisture = (liveReasons and liveReasons.moisture) or 0,
                        wear = (liveReasons and liveReasons.wear) or 0,
                        slope = (liveReasons and liveReasons.slope) or 0
                    }

                    table.insert(result, {
                        fieldId = fid,
                        isOwned = false,
                        isContract = true,
                        nominalAreaHa = (mission.field and resolveFieldAreaHa(mission.field, fid)) or 0,
                        harvestedAreaHa = liveAreaHa,
                        harvestedLiters = liveHarvL,
                        harvestedMassKg = liveHarvMass,
                        lostLiters = liveLostL,
                        lossMoney = liveMoney,
                        fuelUsedL = (farm.currentTrip and farm.currentTrip.fieldId == fid and farm.currentTrip.fuelUsedL) or 0,
                        sessionDuration = liveDuration,
                        qualityImpSum = (fStat and fStat.qualityImpSum) or 0,
                        qualityCrkSum = (fStat and fStat.qualityCrkSum) or 0,
                        qualityVolL = (fStat and fStat.qualityVolL) or 0,
                        qualityWetExSum = (fStat and fStat.qualityWetExSum) or 0,
                        lastCrop = cropName,
                        cropVolumes = {},
                        operationsCount = (liveHarvL > 0 and 1) or 0,
                        lastYear = 1,
                        reasons = fReasons
                    })
                end
            end
        end
    end

    -- 6. Consolidate merged/clustered fields into unified master entries
    if farm.fieldClusterMembers and next(farm.fieldClusterMembers) ~= nil then
        local masterMap = {}
        local nonClusterResult = {}
        local clusterChildMap = {}

        for _, entry in ipairs(result) do
            local fid = entry.fieldId
            local masterId = farm.fieldClusterMembers[fid]
            if not masterId or masterId == fid then
                masterMap[fid] = entry
                table.insert(nonClusterResult, entry)
            else
                clusterChildMap[masterId] = clusterChildMap[masterId] or {}
                table.insert(clusterChildMap[masterId], entry)
            end
        end

        for masterId, children in pairs(clusterChildMap) do
            local master = masterMap[masterId]
            if not master and #children > 0 then
                -- Master was not directly in result, promote first child as master representative
                master = children[1]
                master.fieldId = masterId
                masterMap[masterId] = master
                table.insert(nonClusterResult, master)
                table.remove(children, 1)
            end

            if master then
                master.clusterMembers = master.clusterMembers or { masterId }
                local memberSet = {}
                for _, m in ipairs(master.clusterMembers) do memberSet[m] = true end

                for _, child in ipairs(children) do
                    if not memberSet[child.fieldId] then
                        table.insert(master.clusterMembers, child.fieldId)
                        memberSet[child.fieldId] = true
                    end
                    master.nominalAreaHa = (master.nominalAreaHa or 0) + (child.nominalAreaHa or 0)
                    master.harvestedAreaHa = (master.harvestedAreaHa or 0) + (child.harvestedAreaHa or 0)
                    master.harvestedLiters = (master.harvestedLiters or 0) + (child.harvestedLiters or 0)
                    master.harvestedMassKg = (master.harvestedMassKg or 0) + (child.harvestedMassKg or 0)
                    master.lostLiters = (master.lostLiters or 0) + (child.lostLiters or 0)
                    master.lossMoney = (master.lossMoney or 0) + (child.lossMoney or 0)
                    master.fuelUsedL = (master.fuelUsedL or 0) + (child.fuelUsedL or 0)
                    master.sessionDuration = (master.sessionDuration or 0) + (child.sessionDuration or 0)
                    master.qualityImpSum = (master.qualityImpSum or 0) + (child.qualityImpSum or 0)
                    master.qualityCrkSum = (master.qualityCrkSum or 0) + (child.qualityCrkSum or 0)
                    master.qualityVolL = (master.qualityVolL or 0) + (child.qualityVolL or 0)
                    master.qualityWetExSum = (master.qualityWetExSum or 0) + (child.qualityWetExSum or 0)
                    master.operationsCount = math.max(master.operationsCount or 0, child.operationsCount or 0)
                    if (not master.lastCrop or master.lastCrop == "--") and child.lastCrop and child.lastCrop ~= "--" then
                        master.lastCrop = child.lastCrop
                    end
                    if child.reasons then
                        master.reasons = master.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                        for rK, rV in pairs(child.reasons) do
                            master.reasons[rK] = (master.reasons[rK] or 0) + (rV or 0)
                        end
                    end
                end

                -- Ensure all registered cluster members from farm.fieldClusters are accounted for
                if farm.fieldClusters and farm.fieldClusters[masterId] and farm.fieldClusters[masterId].members then
                    for cId, _ in pairs(farm.fieldClusters[masterId].members) do
                        if not memberSet[cId] then
                            table.insert(master.clusterMembers, cId)
                            memberSet[cId] = true
                            local extraArea = resolveFieldAreaHa(nil, cId)
                            master.nominalAreaHa = (master.nominalAreaHa or 0) + extraArea
                        end
                    end
                end

                table.sort(master.clusterMembers)
            else
                for _, child in ipairs(children) do
                    table.insert(nonClusterResult, child)
                end
            end
        end
        result = nonClusterResult
    end

    -- 6b. Consolidate any client-scanned or server-scanned merged clusters (even before harvest starts)
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    local clientComps = (scanner and scanner.hasClientScan and scanner:hasClientScan() and scanner.clientFarmId == farmId and scanner.clientFarmComponents) or nil
    if clientComps ~= nil then
        local byFid = {}
        for _, entry in ipairs(result) do
            byFid[entry.fieldId] = entry
        end
        local consolidated = {}
        local consumed = {}
        for _, comp in ipairs(clientComps) do
            if comp.isCustom then
                -- Custom player-created plowed plot with no map XML field ID
                local existingCustom = byFid[comp.masterFieldId]
                if existingCustom then
                    consumed[comp.masterFieldId] = true
                    existingCustom.isCustom = true
                    existingCustom.customIndex = comp.customIndex or existingCustom.customIndex or 1
                    existingCustom.nominalAreaHa = comp.realAreaHa or existingCustom.nominalAreaHa or 0
                    existingCustom.realAreaHa = comp.realAreaHa or existingCustom.realAreaHa or 0
                    existingCustom.scannedComp = comp
                    table.insert(consolidated, existingCustom)
                else
                    local topCrop, topCells = "--", -1
                    for _, cInfo in pairs(comp.crops or {}) do
                        if (cInfo.totalCells or 0) > topCells then
                            topCells = cInfo.totalCells or 0
                            topCrop = cInfo.cropName or cInfo.cropKey or "--"
                        end
                    end
                    local cIdx = comp.customIndex or 1
                    table.insert(consolidated, {
                        fieldId = comp.masterFieldId,
                        isCustom = true,
                        customIndex = cIdx,
                        isOwned = true,
                        isContract = false,
                        nominalAreaHa = comp.realAreaHa or 0,
                        realAreaHa = comp.realAreaHa or 0,
                        harvestedAreaHa = 0,
                        harvestedLiters = 0,
                        harvestedMassKg = 0,
                        lostLiters = 0,
                        lossMoney = 0,
                        fuelUsedL = 0,
                        sessionDuration = 0,
                        lastCrop = topCrop,
                        cropVolumes = {},
                        operationsCount = 0,
                        lastYear = 1,
                        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                        scannedComp = comp
                    })
                end
            elseif comp.memberFieldIds and #comp.memberFieldIds > 0 then
                local mId = comp.masterFieldId
                local master = byFid[mId]
                if not master then
                    for _, memId in ipairs(comp.memberFieldIds) do
                        if byFid[memId] then
                            master = byFid[memId]
                            master.fieldId = mId
                            break
                        end
                    end
                end
                if master then
                    master.clusterMembers = {}
                    for _, memId in ipairs(comp.memberFieldIds) do
                        table.insert(master.clusterMembers, memId)
                        if memId ~= master.fieldId and byFid[memId] and not consumed[memId] then
                            local child = byFid[memId]
                            consumed[memId] = true
                            master.harvestedAreaHa = (master.harvestedAreaHa or 0) + (child.harvestedAreaHa or 0)
                            master.harvestedLiters = (master.harvestedLiters or 0) + (child.harvestedLiters or 0)
                            master.harvestedMassKg = (master.harvestedMassKg or 0) + (child.harvestedMassKg or 0)
                            master.qualityImpSum = (master.qualityImpSum or 0) + (child.qualityImpSum or 0)
                            master.qualityCrkSum = (master.qualityCrkSum or 0) + (child.qualityCrkSum or 0)
                            master.qualityVolL = (master.qualityVolL or 0) + (child.qualityVolL or 0)
                            master.qualityWetExSum = (master.qualityWetExSum or 0) + (child.qualityWetExSum or 0)
                            master.lostLiters = (master.lostLiters or 0) + (child.lostLiters or 0)
                            master.lossMoney = (master.lossMoney or 0) + (child.lossMoney or 0)
                            master.fuelUsedL = (master.fuelUsedL or 0) + (child.fuelUsedL or 0)
                            master.sessionDuration = (master.sessionDuration or 0) + (child.sessionDuration or 0)
                            master.operationsCount = math.max(master.operationsCount or 0, child.operationsCount or 0)
                            if (not master.lastCrop or master.lastCrop == "--") and child.lastCrop and child.lastCrop ~= "--" then
                                master.lastCrop = child.lastCrop
                            end
                        end
                    end
                    consumed[master.fieldId] = true
                    master.nominalAreaHa = comp.realAreaHa or master.nominalAreaHa
                    master.realAreaHa = comp.realAreaHa or master.nominalAreaHa
                    master.scannedComp = comp
                    table.sort(master.clusterMembers)
                    table.insert(consolidated, master)
                else
                    -- Synthesize active scanned field (e.g., running contract field) directly from ground-truth scanner
                    local topCrop, topCells = "--", -1
                    for _, cInfo in pairs(comp.crops or {}) do
                        if (cInfo.totalCells or 0) > topCells then
                            topCells = cInfo.totalCells or 0
                            topCrop = cInfo.cropName or cInfo.cropKey or "--"
                        end
                    end
                    local membersCopy = {}
                    for _, memId in ipairs(comp.memberFieldIds) do
                        table.insert(membersCopy, memId)
                        consumed[memId] = true
                    end
                    table.sort(membersCopy)
                    consumed[mId] = true
                    table.insert(consolidated, {
                        fieldId = mId,
                        isOwned = not comp.isContract,
                        isContract = (comp.isContract == true),
                        nominalAreaHa = comp.realAreaHa or 0,
                        realAreaHa = comp.realAreaHa or 0,
                        harvestedAreaHa = 0,
                        harvestedLiters = 0,
                        harvestedMassKg = 0,
                        lostLiters = 0,
                        lossMoney = 0,
                        fuelUsedL = 0,
                        sessionDuration = 0,
                        lastCrop = topCrop,
                        cropVolumes = {},
                        operationsCount = 0,
                        lastYear = 1,
                        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                        clusterMembers = membersCopy,
                        scannedComp = comp
                    })
                end
            end
        end
        for _, entry in ipairs(result) do
            if not consumed[entry.fieldId] then
                table.insert(consolidated, entry)
            end
        end
        result = consolidated
    end

    -- 7. Override nominalAreaHa with scanned realAreaHa when available, and compute financial ledger
    for _, f in ipairs(result) do
        local sf = (farm.scannedFields and farm.scannedFields[f.fieldId])
        if sf and (sf.realAreaHa or 0) > 0.01 then
            f.nominalAreaHa = sf.realAreaHa
            f.realAreaHa = sf.realAreaHa
        elseif farm.fieldClusters and farm.fieldClusters[f.fieldId] and (farm.fieldClusters[f.fieldId].realAreaHa or 0) > 0.01 then
            f.nominalAreaHa = farm.fieldClusters[f.fieldId].realAreaHa
            f.realAreaHa = farm.fieldClusters[f.fieldId].realAreaHa
        end
        local pricePerLiter = 0.35
        if g_currentMission and g_currentMission.economyManager and f.lastCrop and f.lastCrop ~= "--" then
            local ftIdx = g_fillTypeManager and g_fillTypeManager:getFillTypeIndexByName(f.lastCrop)
            if ftIdx and ftIdx ~= FillType.UNKNOWN then
                if g_currentMission.economyManager.getPricePerLiter then
                    pricePerLiter = g_currentMission.economyManager:getPricePerLiter(ftIdx) or pricePerLiter
                end
            end
        end
        f.grossRevenue = (f.harvestedLiters or 0) * pricePerLiter
        f.fuelExpense = (f.fuelUsedL or 0) * 1.45 -- Realistic diesel benchmark ~ $1.45/L
        f.netMargin = f.grossRevenue - f.fuelExpense - (f.lossMoney or 0)
    end

    table.sort(result, function(a, b) return (a.fieldId or 0) < (b.fieldId or 0) end)
    return result
end

---Requests a reset of current trip measurements
function RHM_HarvestTracker:resetTrip(farmId, user)
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return false
    end
    local farm = self:getFarmData(farmId)

    -- Check farm management rights
    if user and not hasFarmManagementRights(farmId, user) then
        return false
    end

    local record = self:archiveTripToHistory(farmId)

    if g_currentMission:getIsServer() and g_server then
        -- Broadcast reset confirmation to clients
        g_server:broadcastEvent(RHM_HarvestResetTripEvent.new(farmId, nil, type(record) == "table" and record or nil, farm.currentTrip and farm.currentTrip.lastMachineKey), nil, nil, nil)
    end
    return true
end

---EN: Resets trip odometer for a specific combine or entire farm
---UA: Скидає одометр сесії для конкретного комбайна або всієї ферми
function RHM_HarvestTracker:resetTripForMachineKey(farmId, machineKey, user)
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return false
    end
    if user and not hasFarmManagementRights(farmId, user) then return false end
    local record = self:archiveAndResetCombineTrip(farmId, machineKey, nil)
    if record == false then return false end
    if g_server then
        g_server:broadcastEvent(RHM_HarvestResetTripEvent.new(farmId, machineKey, type(record) == "table" and record or nil), nil, nil, nil)
    end
    return true
end

function RHM_HarvestTracker:resetTripForCombine(farmId, combine, user)
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return false
    end
    if user and not hasFarmManagementRights(farmId, user) then
        return false
    end
    if combine then
        local machineKey = RHM_HarvestTracker.getMachineKey(combine)
        local record = self:archiveAndResetCombineTrip(farmId, machineKey, combine)
        if g_currentMission:getIsServer() and g_server then
            g_server:broadcastEvent(RHM_HarvestResetTripEvent.new(farmId, combine, type(record) == "table" and record or nil, machineKey), nil, nil, nil)
        end
        return true
    end
    return self:resetTrip(farmId, user)
end

---EN: Records elevator grading bonus/deduction delta onto the current year's farm statistics.
---UA: Записує надбавку або утримання елеватора за якість у річну статистику ферми.
function RHM_HarvestTracker:recordElevatorQualityDelta(farmId, deltaMoney, grade, liters)
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return
    end
    local farm = self:getFarmData(farmId)
    if farm == nil then
        return
    end
    local currentYear = 1
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
        currentYear = g_currentMission.environment.currentYear
    end
    farm.yearlyStats = farm.yearlyStats or {}
    local yStat = farm.yearlyStats[currentYear]
    if yStat == nil then
        yStat = {
            year = currentYear,
            harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
            lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0,
            avgSpeedSum = 0, avgSpeedCount = 0, avgLoadSum = 0, avgLoadCount = 0,
            fieldOperations = 0,
            qualityImpSum = 0, qualityCrkSum = 0, qualityVolL = 0, qualityWetExSum = 0,
            elevatorQualityDelta = 0, gradedSalesCount = 0,
            reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
            cropVolumes = {}
        }
        farm.yearlyStats[currentYear] = yStat
    end
    yStat.elevatorQualityDelta = (yStat.elevatorQualityDelta or 0) + (deltaMoney or 0)
    yStat.gradedSalesCount = (yStat.gradedSalesCount or 0) + 1
    self:getPendingFarmSync(farmId).yearlyStats[currentYear] = yStat
    self:markDataDirty()
end

---Updates farm settings
function RHM_HarvestTracker:updateFarmSettings(farmId, newSettings, user)
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID)
        or newSettings == nil then
        return false
    end
    local farm = self:getFarmData(farmId)

    if user and not hasFarmManagementRights(farmId, user) then
        return false
    end

    if newSettings.aiSpeedLimiter ~= nil then farm.farmSettings.aiSpeedLimiter = newSettings.aiSpeedLimiter end
    if newSettings.aiMaxLossPct ~= nil then farm.farmSettings.aiMaxLossPct = newSettings.aiMaxLossPct end
    if newSettings.volunteerCrops ~= nil then farm.farmSettings.volunteerCrops = newSettings.volunteerCrops end
    if newSettings.autoResetMode ~= nil then
        farm.farmSettings.autoResetMode = newSettings.autoResetMode
        farm.farmSettings.autoResetOnFieldChange = (newSettings.autoResetMode ~= 3)
    elseif newSettings.autoResetOnFieldChange ~= nil then
        farm.farmSettings.autoResetOnFieldChange = newSettings.autoResetOnFieldChange
        farm.farmSettings.autoResetMode = newSettings.autoResetOnFieldChange and 1 or 3
    end

    if g_currentMission:getIsServer() and g_server then
        g_server:broadcastEvent(RHM_HarvestFarmSettingsEvent.new(farmId, farm.farmSettings), nil, nil, nil)
    end
    return true
end

---Broadcasts updated trip stats to all connected clients
function RHM_HarvestTracker:broadcastUpdates()
    if not g_server then return end
    for farmId, pending in pairs(self.pendingFarmSync or {}) do
        g_server:broadcastEvent(RHM_HarvestUpdateStatsEvent.new(farmId, pending), nil, nil, nil)
    end
    self.pendingFarmSync = {}
end

-- ============================================================================
-- PERSISTENCE: Save & Load XML
-- ============================================================================

function RHM_HarvestTracker:saveToXMLFile(xmlFile, rootKey)
    local farmIndex = 0
    for farmId, farm in pairs(self.farms) do
        local farmKey = string.format("%s.farm(%d)", rootKey, farmIndex)
        setXMLInt(xmlFile, farmKey .. "#farmId", farmId)

        -- Current Trip
        local trip = farm.currentTrip
        local tripKey = farmKey .. ".currentTrip"
        setXMLInt(xmlFile, tripKey .. "#fieldId", trip.fieldId or 0)
        setXMLString(xmlFile, tripKey .. "#cropName", trip.cropName or "UNKNOWN")
        setXMLInt(xmlFile, tripKey .. "#fillTypeIndex", trip.fillTypeIndex or FillType.UNKNOWN)
        setXMLFloat(xmlFile, tripKey .. "#harvested", trip.harvestedLiters or 0)
        setXMLFloat(xmlFile, tripKey .. "#harvestedMass", trip.harvestedMassKg or 0)
        setXMLFloat(xmlFile, tripKey .. "#harvestedArea", trip.harvestedAreaHa or 0)
        setXMLFloat(xmlFile, tripKey .. "#lost", trip.lostLiters or 0)
        setXMLFloat(xmlFile, tripKey .. "#lossMoney", trip.lossMoney or 0)
        setXMLFloat(xmlFile, tripKey .. "#fuelUsedL", trip.fuelUsedL or 0)
        setXMLFloat(xmlFile, tripKey .. "#duration", trip.sessionDuration or 0)
        setXMLFloat(xmlFile, tripKey .. "#avgSpeedSum", trip.avgSpeedSum or 0)
        setXMLInt(xmlFile, tripKey .. "#avgSpeedCount", trip.avgSpeedCount or 0)
        setXMLFloat(xmlFile, tripKey .. "#avgLoadSum", trip.avgLoadSum or 0)
        setXMLInt(xmlFile, tripKey .. "#avgLoadCount", trip.avgLoadCount or 0)
        setXMLFloat(xmlFile, tripKey .. "#qualityImpSum", trip.qualityImpSum or 0)
        setXMLFloat(xmlFile, tripKey .. "#qualityCrkSum", trip.qualityCrkSum or 0)
        setXMLFloat(xmlFile, tripKey .. "#qualityVolL", trip.qualityVolL or 0)
        setXMLFloat(xmlFile, tripKey .. "#qualityWetExSum", trip.qualityWetExSum or 0)
        setXMLString(xmlFile, tripKey .. "#efficiencyRank", trip.efficiencyRank or "A")
        setXMLBool(xmlFile, tripKey .. "#isActive", trip.isActive == true)
        setXMLBool(xmlFile, tripKey .. "#isContract", trip.isContract == true)
        if trip.lastMachineKey then
            setXMLString(xmlFile, tripKey .. "#lastMachineKey", trip.lastMachineKey)
        end

        local tReasons = trip.reasons or {}
        setXMLFloat(xmlFile, tripKey .. ".reasons#speed", tReasons.speed or 0)
        setXMLFloat(xmlFile, tripKey .. ".reasons#settings", tReasons.settings or 0)
        setXMLFloat(xmlFile, tripKey .. ".reasons#moisture", tReasons.moisture or 0)
        setXMLFloat(xmlFile, tripKey .. ".reasons#wear", tReasons.wear or 0)
        setXMLFloat(xmlFile, tripKey .. ".reasons#slope", tReasons.slope or 0)

        -- Per-Combine Trip Odometers
        local combineTripsKey = farmKey .. ".combineTrips"
        local cIdx = 0
        if farm.combineTrips then
            for machineKey, mTrip in pairs(farm.combineTrips) do
                local mKey = string.format("%s.combine(%d)", combineTripsKey, cIdx)
                setXMLString(xmlFile, mKey .. "#machineKey", machineKey)
                setXMLInt(xmlFile, mKey .. "#fieldId", mTrip.fieldId or 0)
                setXMLString(xmlFile, mKey .. "#cropName", mTrip.cropName or "--")
                setXMLInt(xmlFile, mKey .. "#fillTypeIndex", mTrip.fillTypeIndex or FillType.UNKNOWN)
                setXMLFloat(xmlFile, mKey .. "#harvested", mTrip.harvestedLiters or 0)
                setXMLFloat(xmlFile, mKey .. "#harvestedMass", mTrip.harvestedMassKg or 0)
                setXMLFloat(xmlFile, mKey .. "#harvestedArea", mTrip.harvestedAreaHa or 0)
                setXMLFloat(xmlFile, mKey .. "#lost", mTrip.lostLiters or 0)
                setXMLFloat(xmlFile, mKey .. "#lossMoney", mTrip.lossMoney or 0)
                setXMLFloat(xmlFile, mKey .. "#fuelUsedL", mTrip.fuelUsedL or 0)
                setXMLFloat(xmlFile, mKey .. "#duration", mTrip.sessionDuration or 0)
                setXMLFloat(xmlFile, mKey .. "#avgSpeedSum", mTrip.avgSpeedSum or 0)
                setXMLInt(xmlFile, mKey .. "#avgSpeedCount", mTrip.avgSpeedCount or 0)
                setXMLFloat(xmlFile, mKey .. "#avgLoadSum", mTrip.avgLoadSum or 0)
                setXMLInt(xmlFile, mKey .. "#avgLoadCount", mTrip.avgLoadCount or 0)
                setXMLFloat(xmlFile, mKey .. "#qualityImpSum", mTrip.qualityImpSum or 0)
                setXMLFloat(xmlFile, mKey .. "#qualityCrkSum", mTrip.qualityCrkSum or 0)
                setXMLFloat(xmlFile, mKey .. "#qualityVolL", mTrip.qualityVolL or 0)
                setXMLFloat(xmlFile, mKey .. "#qualityWetExSum", mTrip.qualityWetExSum or 0)
                setXMLString(xmlFile, mKey .. "#efficiencyRank", mTrip.efficiencyRank or "A")
                setXMLBool(xmlFile, mKey .. "#isActive", mTrip.isActive == true)
                setXMLBool(xmlFile, mKey .. "#isContract", mTrip.isContract == true)

                if mTrip.reasons then
                    setXMLFloat(xmlFile, mKey .. ".reasons#speed", mTrip.reasons.speed or 0)
                    setXMLFloat(xmlFile, mKey .. ".reasons#settings", mTrip.reasons.settings or 0)
                    setXMLFloat(xmlFile, mKey .. ".reasons#moisture", mTrip.reasons.moisture or 0)
                    setXMLFloat(xmlFile, mKey .. ".reasons#wear", mTrip.reasons.wear or 0)
                    setXMLFloat(xmlFile, mKey .. ".reasons#slope", mTrip.reasons.slope or 0)
                end
                cIdx = cIdx + 1
            end
        end

        -- Farm Settings
        local setKey = farmKey .. ".farmSettings"
        local fSettings = farm.farmSettings or {}
        setXMLBool(xmlFile, setKey .. "#aiSpeedLimiter", fSettings.aiSpeedLimiter == true)
        setXMLFloat(xmlFile, setKey .. "#aiMaxLossPct", fSettings.aiMaxLossPct or 2.0)
        setXMLBool(xmlFile, setKey .. "#volunteerCrops", fSettings.volunteerCrops == true)
        setXMLBool(xmlFile, setKey .. "#autoResetOnFieldChange", fSettings.autoResetOnFieldChange == true)
        setXMLInt(xmlFile, setKey .. "#autoResetMode", fSettings.autoResetMode or 1)

        -- Fleet Stats (exclude contract/mission and temporary leased combines)
        local fleetKey = farmKey .. ".fleetStats"
        local vIdx = 0
        for key, v in pairs(farm.fleetStats) do
            local isRented = v.isMission or v.isLeased or v.isRental or RHM_HarvestTracker.isMissionCombine(nil, v.name, key)
            if not isRented then
                local vKey = string.format("%s.vehicle(%d)", fleetKey, vIdx)
                setXMLString(xmlFile, vKey .. "#key", key)
                setXMLString(xmlFile, vKey .. "#name", v.name or "Harvester")
                setXMLFloat(xmlFile, vKey .. "#workHours", (v.workSeconds or 0) / 3600.0)
                setXMLFloat(xmlFile, vKey .. "#totalHarvested", v.totalHarvested or 0)
                setXMLFloat(xmlFile, vKey .. "#totalLost", v.totalLost or 0)
                vIdx = vIdx + 1
            end
        end

        -- Yearly Statistics (per-season continuous aggregate)
        local yearKey = farmKey .. ".yearlyStats"
        local yIdx = 0
        if farm.yearlyStats then
            for y, yStat in pairs(farm.yearlyStats) do
                local sKey = string.format("%s.season(%d)", yearKey, yIdx)
                setXMLInt(xmlFile, sKey .. "#year", yStat.year or y or 1)
                setXMLFloat(xmlFile, sKey .. "#harvested", yStat.harvestedLiters or 0)
                setXMLFloat(xmlFile, sKey .. "#harvestedMass", yStat.harvestedMassKg or 0)
                setXMLFloat(xmlFile, sKey .. "#harvestedArea", yStat.harvestedAreaHa or 0)
                setXMLFloat(xmlFile, sKey .. "#lost", yStat.lostLiters or 0)
                setXMLFloat(xmlFile, sKey .. "#lossMoney", yStat.lossMoney or 0)
                setXMLFloat(xmlFile, sKey .. "#fuelUsedL", yStat.fuelUsedL or 0)
                setXMLFloat(xmlFile, sKey .. "#duration", yStat.sessionDuration or 0)
                setXMLFloat(xmlFile, sKey .. "#avgSpeedSum", yStat.avgSpeedSum or 0)
                setXMLInt(xmlFile, sKey .. "#avgSpeedCount", yStat.avgSpeedCount or 0)
                setXMLFloat(xmlFile, sKey .. "#avgLoadSum", yStat.avgLoadSum or 0)
                setXMLInt(xmlFile, sKey .. "#avgLoadCount", yStat.avgLoadCount or 0)
                setXMLInt(xmlFile, sKey .. "#fieldOperations", yStat.fieldOperations or 0)
                setXMLFloat(xmlFile, sKey .. "#qualityImpSum", yStat.qualityImpSum or 0)
                setXMLFloat(xmlFile, sKey .. "#qualityCrkSum", yStat.qualityCrkSum or 0)
                setXMLFloat(xmlFile, sKey .. "#qualityVolL", yStat.qualityVolL or 0)
                setXMLFloat(xmlFile, sKey .. "#qualityWetExSum", yStat.qualityWetExSum or 0)
                setXMLFloat(xmlFile, sKey .. "#elevatorQualityDelta", yStat.elevatorQualityDelta or 0)
                setXMLInt(xmlFile, sKey .. "#gradedSalesCount", yStat.gradedSalesCount or 0)

                if yStat.reasons then
                    setXMLFloat(xmlFile, sKey .. ".reasons#speed", yStat.reasons.speed or 0)
                    setXMLFloat(xmlFile, sKey .. ".reasons#settings", yStat.reasons.settings or 0)
                    setXMLFloat(xmlFile, sKey .. ".reasons#moisture", yStat.reasons.moisture or 0)
                    setXMLFloat(xmlFile, sKey .. ".reasons#wear", yStat.reasons.wear or 0)
                    setXMLFloat(xmlFile, sKey .. ".reasons#slope", yStat.reasons.slope or 0)
                end

                if yStat.cropVolumes then
                    local cIdx = 0
                    for cName, cLit in pairs(yStat.cropVolumes) do
                        local cKey = string.format("%s.crops.crop(%d)", sKey, cIdx)
                        setXMLString(xmlFile, cKey .. "#name", cName)
                        setXMLFloat(xmlFile, cKey .. "#liters", cLit)
                        cIdx = cIdx + 1
                    end
                end
                yIdx = yIdx + 1
            end
        end

        -- Field Statistics (per-field cumulative)
        local fieldsKey = farmKey .. ".fieldStats"
        local fIdx = 0
        if farm.fieldStats then
            for fieldId, fStat in pairs(farm.fieldStats) do
                local fKey = string.format("%s.field(%d)", fieldsKey, fIdx)
                setXMLInt(xmlFile, fKey .. "#fieldId", fieldId or fStat.fieldId or 0)
                setXMLFloat(xmlFile, fKey .. "#harvested", fStat.harvestedLiters or 0)
                setXMLFloat(xmlFile, fKey .. "#harvestedMass", fStat.harvestedMassKg or 0)
                setXMLFloat(xmlFile, fKey .. "#harvestedArea", fStat.harvestedAreaHa or 0)
                setXMLFloat(xmlFile, fKey .. "#duration", fStat.sessionDuration or 0)
                setXMLFloat(xmlFile, fKey .. "#lost", fStat.lostLiters or 0)
                setXMLFloat(xmlFile, fKey .. "#lossMoney", fStat.lossMoney or 0)
                setXMLFloat(xmlFile, fKey .. "#fuelUsedL", fStat.fuelUsedL or 0)
                setXMLInt(xmlFile, fKey .. "#operationsCount", fStat.operationsCount or 0)
                setXMLBool(xmlFile, fKey .. "#isContract", fStat.isContract == true)
                setXMLString(xmlFile, fKey .. "#lastCropName", fStat.lastCropName or fStat.lastCrop or "--")
                setXMLFloat(xmlFile, fKey .. "#avgSpeedSum", fStat.avgSpeedSum or 0)
                setXMLInt(xmlFile, fKey .. "#avgSpeedCount", fStat.avgSpeedCount or 0)
                setXMLFloat(xmlFile, fKey .. "#avgLoadSum", fStat.avgLoadSum or 0)
                setXMLInt(xmlFile, fKey .. "#avgLoadCount", fStat.avgLoadCount or 0)
                setXMLInt(xmlFile, fKey .. "#lastYear", fStat.lastYear or 1)
                setXMLFloat(xmlFile, fKey .. "#qualityImpSum", fStat.qualityImpSum or 0)
                setXMLFloat(xmlFile, fKey .. "#qualityCrkSum", fStat.qualityCrkSum or 0)
                setXMLFloat(xmlFile, fKey .. "#qualityVolL", fStat.qualityVolL or 0)
                setXMLFloat(xmlFile, fKey .. "#qualityWetExSum", fStat.qualityWetExSum or 0)
                local r = fStat.reasons or {}
                setXMLFloat(xmlFile, fKey .. "#reasonSpeed", r.speed or 0)
                setXMLFloat(xmlFile, fKey .. "#reasonSettings", r.settings or 0)
                setXMLFloat(xmlFile, fKey .. "#reasonMoisture", r.moisture or 0)
                setXMLFloat(xmlFile, fKey .. "#reasonWear", r.wear or 0)
                setXMLFloat(xmlFile, fKey .. "#reasonSlope", r.slope or 0)
                if fStat.cropVolumes then
                    local cvIdx = 0
                    for cName, cLit in pairs(fStat.cropVolumes) do
                        local cKey = string.format("%s.crops.crop(%d)", fKey, cvIdx)
                        setXMLString(xmlFile, cKey .. "#name", cName)
                        setXMLFloat(xmlFile, cKey .. "#liters", cLit or 0)
                        cvIdx = cvIdx + 1
                    end
                end
                if fStat.strawStats and ((fStat.strawStats.harvestedLiters or 0) > 0 or (fStat.strawStats.harvestedAreaHa or 0) > 0) then
                    local ss = fStat.strawStats
                    local sPath = fKey .. ".straw"
                    setXMLFloat(xmlFile, sPath .. "#harvested", ss.harvestedLiters or 0)
                    setXMLFloat(xmlFile, sPath .. "#harvestedMass", ss.harvestedMassKg or 0)
                    setXMLFloat(xmlFile, sPath .. "#harvestedArea", ss.harvestedAreaHa or 0)
                    setXMLFloat(xmlFile, sPath .. "#lost", ss.lostLiters or 0)
                    setXMLFloat(xmlFile, sPath .. "#lossMoney", ss.lossMoney or 0)
                    setXMLFloat(xmlFile, sPath .. "#fuelUsedL", ss.fuelUsedL or 0)
                    setXMLFloat(xmlFile, sPath .. "#duration", ss.sessionDuration or 0)
                    setXMLInt(xmlFile, sPath .. "#operationsCount", ss.operationsCount or 0)
                end
                fIdx = fIdx + 1
            end
        end

        -- Season History (archive)
        local histKey = farmKey .. ".seasonHistory"
        for hIdx, entry in ipairs(farm.seasonHistory or {}) do
            local eKey = string.format("%s.entry(%d)", histKey, hIdx - 1)
            setXMLInt(xmlFile, eKey .. "#year", entry.year or 1)
            setXMLInt(xmlFile, eKey .. "#fieldId", entry.fieldId or 0)
            setXMLBool(xmlFile, eKey .. "#isContract", entry.isContract == true)
            setXMLString(xmlFile, eKey .. "#cropName", entry.cropName or "UNKNOWN")
            setXMLFloat(xmlFile, eKey .. "#harvested", entry.harvested or 0)
            setXMLFloat(xmlFile, eKey .. "#harvestedMass", entry.harvestedMassKg or 0)
            setXMLFloat(xmlFile, eKey .. "#lost", entry.lost or 0)
            setXMLFloat(xmlFile, eKey .. "#lossMoney", entry.lossMoney or 0)
            setXMLFloat(xmlFile, eKey .. "#fuelUsed", entry.fuelUsed or 0)
            setXMLFloat(xmlFile, eKey .. "#duration", entry.sessionDuration or 0)
            setXMLFloat(xmlFile, eKey .. "#areaHa", entry.areaHa or 0)
            setXMLFloat(xmlFile, eKey .. "#qualityImpSum", entry.qualityImpSum or 0)
            setXMLFloat(xmlFile, eKey .. "#qualityCrkSum", entry.qualityCrkSum or 0)
            setXMLFloat(xmlFile, eKey .. "#qualityVolL", entry.qualityVolL or 0)
            setXMLFloat(xmlFile, eKey .. "#qualityWetExSum", entry.qualityWetExSum or 0)
            setXMLString(xmlFile, eKey .. "#efficiencyRank", entry.efficiencyRank or "A")
            setXMLString(xmlFile, eKey .. "#dominantReason", entry.dominantReason or "speed")
            setXMLString(xmlFile, eKey .. "#machineName", entry.machineName or "")
            setXMLString(xmlFile, eKey .. "#machineKey", entry.machineKey or "")
        end

        -- Field Clusters (Merged fields persistence)
        local clusterKey = farmKey .. ".fieldClusters"
        local clIdx = 0
        if farm.fieldClusters then
            for masterId, cluster in pairs(farm.fieldClusters) do
                local cEntryKey = string.format("%s.cluster(%d)", clusterKey, clIdx)
                setXMLInt(xmlFile, cEntryKey .. "#masterId", masterId)
                if cluster.realAreaHa and cluster.realAreaHa > 0.01 then
                    setXMLFloat(xmlFile, cEntryKey .. "#realAreaHa", cluster.realAreaHa)
                end
                local mIdx = 0
                if cluster.members then
                    for memberId, _ in pairs(cluster.members) do
                        local mEntryKey = string.format("%s.member(%d)", cEntryKey, mIdx)
                        setXMLInt(xmlFile, mEntryKey .. "#fieldId", memberId)
                        mIdx = mIdx + 1
                    end
                end
                clIdx = clIdx + 1
            end
        end

        -- Scanned Fields (Ground-truth real area & per-crop standing area persistence)
        local scannedKey = farmKey .. ".scannedFields"
        local sfIdx = 0
        if farm.scannedFields then
            for masterId, sf in pairs(farm.scannedFields) do
                local sEntryKey = string.format("%s.field(%d)", scannedKey, sfIdx)
                setXMLInt(xmlFile, sEntryKey .. "#masterId", masterId)
                setXMLFloat(xmlFile, sEntryKey .. "#realAreaHa", sf.realAreaHa or 0)
                setXMLFloat(xmlFile, sEntryKey .. "#baseXmlAreaHa", sf.baseXmlAreaHa or 0)
                setXMLBool(xmlFile, sEntryKey .. "#isContract", sf.isContract == true)
                setXMLBool(xmlFile, sEntryKey .. "#isCustom", sf.isCustom == true)
                setXMLInt(xmlFile, sEntryKey .. "#scannedYear", sf.scannedYear or 1)
                setXMLInt(xmlFile, sEntryKey .. "#scannedDay", sf.scannedDay or 1)
                setXMLInt(xmlFile, sEntryKey .. "#scannedPeriod", sf.scannedPeriod or 1)
                local memStr = (sf.memberFieldIds and #sf.memberFieldIds > 0) and table.concat(sf.memberFieldIds, ",") or ""
                setXMLString(xmlFile, sEntryKey .. "#members", memStr)
                local cIdx = 0
                if sf.crops then
                    for cKey, cInfo in pairs(sf.crops) do
                        local cEntryKey = string.format("%s.crop(%d)", sEntryKey, cIdx)
                        setXMLString(xmlFile, cEntryKey .. "#key", cKey)
                        setXMLString(xmlFile, cEntryKey .. "#cropName", cInfo.cropName or cKey)
                        setXMLFloat(xmlFile, cEntryKey .. "#totalAreaHa", cInfo.totalAreaHa or 0)
                        setXMLFloat(xmlFile, cEntryKey .. "#remainingHa", cInfo.remainingHa or 0)
                        setXMLFloat(xmlFile, cEntryKey .. "#cutAreaHa", cInfo.cutAreaHa or 0)
                        setXMLString(xmlFile, cEntryKey .. "#stateKey", cInfo.stateKey or "growing")
                        cIdx = cIdx + 1
                    end
                end
                sfIdx = sfIdx + 1
            end
        end

        farmIndex = farmIndex + 1
    end
end

function RHM_HarvestTracker:loadFromXMLFile(xmlFile, rootKey)
    local env = g_currentMission and g_currentMission.environment
    local missionInfo = g_currentMission and g_currentMission.missionInfo
    local savedYear = getXMLInt(xmlFile, rootKey .. "#savedYear") or 0
    local savedPlayTime = getXMLFloat(xmlFile, rootKey .. "#savedPlayTime") or 0
    local curYear = (env and env.currentYear) or 0
    local curPlayTime = (missionInfo and missionInfo.playTime) or 0
    local isRollbackDetected = (savedPlayTime > 0 and curPlayTime > 0 and savedPlayTime > (curPlayTime + 2.0))
        or (savedYear > 0 and curYear > 0 and savedYear > curYear)
    self._lastLoadWasRollback = isRollbackDetected
    if isRollbackDetected then
        Logging.devWarning("RHM [LOAD]: Savegame epoch mismatch (savedPlayTime=%.1f > curPlayTime=%.1f or year %d > %d) -> marking field caches for terrain rescan.",
            savedPlayTime, curPlayTime, savedYear, curYear)
    end

    local farmIndex = 0
    while true do
        local farmKey = string.format("%s.farm(%d)", rootKey, farmIndex)
        if not hasXMLProperty(xmlFile, farmKey) then
            break
        end

        local farmId = getXMLInt(xmlFile, farmKey .. "#farmId") or 1
        local farm = self:getFarmData(farmId)

        -- Current Trip
        local tripKey = farmKey .. ".currentTrip"
        if hasXMLProperty(xmlFile, tripKey) then
            farm.currentTrip.fieldId = getXMLInt(xmlFile, tripKey .. "#fieldId") or 0
            farm.currentTrip.cropName = getXMLString(xmlFile, tripKey .. "#cropName") or "UNKNOWN"
            farm.currentTrip.fillTypeIndex = getXMLInt(xmlFile, tripKey .. "#fillTypeIndex") or FillType.UNKNOWN
            farm.currentTrip.harvestedLiters = getXMLFloat(xmlFile, tripKey .. "#harvested") or 0
            farm.currentTrip.harvestedMassKg = getXMLFloat(xmlFile, tripKey .. "#harvestedMass") or 0
            farm.currentTrip.harvestedAreaHa = getXMLFloat(xmlFile, tripKey .. "#harvestedArea") or 0
            farm.currentTrip.lostLiters = getXMLFloat(xmlFile, tripKey .. "#lost") or 0
            farm.currentTrip.lossMoney = getXMLFloat(xmlFile, tripKey .. "#lossMoney") or 0
            farm.currentTrip.fuelUsedL = getXMLFloat(xmlFile, tripKey .. "#fuelUsedL") or 0
            farm.currentTrip.sessionDuration = getXMLFloat(xmlFile, tripKey .. "#duration") or 0
            farm.currentTrip.avgSpeedSum = getXMLFloat(xmlFile, tripKey .. "#avgSpeedSum") or 0
            farm.currentTrip.avgSpeedCount = getXMLInt(xmlFile, tripKey .. "#avgSpeedCount") or 0
            farm.currentTrip.avgLoadSum = getXMLFloat(xmlFile, tripKey .. "#avgLoadSum") or 0
            farm.currentTrip.avgLoadCount = getXMLInt(xmlFile, tripKey .. "#avgLoadCount") or 0
            farm.currentTrip.qualityImpSum = getXMLFloat(xmlFile, tripKey .. "#qualityImpSum") or 0
            farm.currentTrip.qualityCrkSum = getXMLFloat(xmlFile, tripKey .. "#qualityCrkSum") or 0
            farm.currentTrip.qualityVolL = getXMLFloat(xmlFile, tripKey .. "#qualityVolL") or 0
            farm.currentTrip.qualityWetExSum = getXMLFloat(xmlFile, tripKey .. "#qualityWetExSum") or 0
            farm.currentTrip.efficiencyRank = getXMLString(xmlFile, tripKey .. "#efficiencyRank") or "A"
            local isAct = getXMLBool(xmlFile, tripKey .. "#isActive")
            if isAct ~= nil then farm.currentTrip.isActive = false end
            farm.currentTrip.isContract = getXMLBool(xmlFile, tripKey .. "#isContract") or false
            farm.currentTrip.lastMachineKey = getXMLString(xmlFile, tripKey .. "#lastMachineKey")

            farm.currentTrip.reasons.speed = getXMLFloat(xmlFile, tripKey .. ".reasons#speed") or 0
            farm.currentTrip.reasons.settings = getXMLFloat(xmlFile, tripKey .. ".reasons#settings") or 0
            farm.currentTrip.reasons.moisture = getXMLFloat(xmlFile, tripKey .. ".reasons#moisture") or 0
            farm.currentTrip.reasons.wear = getXMLFloat(xmlFile, tripKey .. ".reasons#wear") or 0
            farm.currentTrip.reasons.slope = getXMLFloat(xmlFile, tripKey .. ".reasons#slope") or 0

            local totalBio = farm.currentTrip.harvestedLiters + farm.currentTrip.lostLiters
            local lossPct = (totalBio > 0) and ((farm.currentTrip.lostLiters / totalBio) * 100.0) or 0
            farm.currentTrip.efficiencyRank = RHM_HarvestTracker.calculateEfficiencyRank(lossPct)
        end

        -- Per-Combine Trip Odometers
        local combineTripsKey = farmKey .. ".combineTrips"
        farm.combineTrips = farm.combineTrips or {}
        local cIdx = 0
        while true do
            local mKey = string.format("%s.combine(%d)", combineTripsKey, cIdx)
            if not hasXMLProperty(xmlFile, mKey) then break end
            local machineKey = getXMLString(xmlFile, mKey .. "#machineKey")
            if machineKey and machineKey ~= "" then
                local mCrop = getXMLString(xmlFile, mKey .. "#cropName") or "--"
                local mHarvL = getXMLFloat(xmlFile, mKey .. "#harvested") or 0
                local mAreaHa = getXMLFloat(xmlFile, mKey .. "#harvestedArea") or 0
                local isEmptyNet = (machineKey:find("_net%d+$") ~= nil) and mHarvL <= 0.1 and mAreaHa <= 0.001
                if not isEmptyNet then
                    local mMassKg = getXMLFloat(xmlFile, mKey .. "#harvestedMass") or 0
                    if RHM_HarvestTracker.isStrawCropName(mCrop) then
                        mMassKg = RHM_HarvestTracker.sanitizeStrawMassKg(mHarvL, mMassKg, mCrop)
                    end
                    if RHM_HarvestTracker.isNonCropUtilityName(mCrop) then
                        mCrop = "--"
                    end
                    local mTrip = {
                        fieldId = getXMLInt(xmlFile, mKey .. "#fieldId") or 0,
                        cropName = mCrop,
                        fillTypeIndex = getXMLInt(xmlFile, mKey .. "#fillTypeIndex") or FillType.UNKNOWN,
                        harvestedLiters = mHarvL,
                        harvestedMassKg = mMassKg,
                        harvestedAreaHa = mAreaHa,
                        lostLiters = getXMLFloat(xmlFile, mKey .. "#lost") or 0,
                        lossMoney = getXMLFloat(xmlFile, mKey .. "#lossMoney") or 0,
                        fuelUsedL = getXMLFloat(xmlFile, mKey .. "#fuelUsedL") or 0,
                        sessionDuration = getXMLFloat(xmlFile, mKey .. "#duration") or 0,
                        avgSpeedSum = getXMLFloat(xmlFile, mKey .. "#avgSpeedSum") or 0,
                        avgSpeedCount = getXMLInt(xmlFile, mKey .. "#avgSpeedCount") or 0,
                        avgLoadSum = getXMLFloat(xmlFile, mKey .. "#avgLoadSum") or 0,
                        avgLoadCount = getXMLInt(xmlFile, mKey .. "#avgLoadCount") or 0,
                        qualityImpSum = getXMLFloat(xmlFile, mKey .. "#qualityImpSum") or 0,
                        qualityCrkSum = getXMLFloat(xmlFile, mKey .. "#qualityCrkSum") or 0,
                        qualityVolL = getXMLFloat(xmlFile, mKey .. "#qualityVolL") or 0,
                        qualityWetExSum = getXMLFloat(xmlFile, mKey .. "#qualityWetExSum") or 0,
                        efficiencyRank = getXMLString(xmlFile, mKey .. "#efficiencyRank") or "A",
                        isActive = false,
                        isContract = getXMLBool(xmlFile, mKey .. "#isContract") or false,
                        reasons = {
                            speed = getXMLFloat(xmlFile, mKey .. ".reasons#speed") or 0,
                            settings = getXMLFloat(xmlFile, mKey .. ".reasons#settings") or 0,
                            moisture = getXMLFloat(xmlFile, mKey .. ".reasons#moisture") or 0,
                            wear = getXMLFloat(xmlFile, mKey .. ".reasons#wear") or 0,
                            slope = getXMLFloat(xmlFile, mKey .. ".reasons#slope") or 0
                        }
                    }
                    farm.combineTrips[machineKey] = mTrip
                end
            end
            cIdx = cIdx + 1
        end

        -- Farm Settings
        local setKey = farmKey .. ".farmSettings"
        if hasXMLProperty(xmlFile, setKey) then
            local aiLim = getXMLBool(xmlFile, setKey .. "#aiSpeedLimiter")
            if aiLim ~= nil then farm.farmSettings.aiSpeedLimiter = aiLim end
            local aiLoss = getXMLFloat(xmlFile, setKey .. "#aiMaxLossPct")
            if aiLoss ~= nil then farm.farmSettings.aiMaxLossPct = aiLoss end
            local vol = getXMLBool(xmlFile, setKey .. "#volunteerCrops")
            if vol ~= nil then farm.farmSettings.volunteerCrops = vol end
            local autoRes = getXMLBool(xmlFile, setKey .. "#autoResetOnFieldChange")
            if autoRes ~= nil then farm.farmSettings.autoResetOnFieldChange = autoRes end
            local autoMode = getXMLInt(xmlFile, setKey .. "#autoResetMode")
            if autoMode ~= nil then
                farm.farmSettings.autoResetMode = autoMode
            elseif autoRes ~= nil then
                farm.farmSettings.autoResetMode = autoRes and 1 or 3
            end
        end

        -- Fleet Stats
        local fleetKey = farmKey .. ".fleetStats"
        local vIdx = 0
        while true do
            local vKey = string.format("%s.vehicle(%d)", fleetKey, vIdx)
            if not hasXMLProperty(xmlFile, vKey) then break end
            local key = getXMLString(xmlFile, vKey .. "#key") or ("v" .. vIdx)
            local name = getXMLString(xmlFile, vKey .. "#name") or "Harvester"
            local workHours = getXMLFloat(xmlFile, vKey .. "#workHours") or 0
            local totHarvest = getXMLFloat(xmlFile, vKey .. "#totalHarvested") or 0
            local totLost = getXMLFloat(xmlFile, vKey .. "#totalLost") or 0

            -- Skip contract / mission rental vehicles from savegame fleet
            if not RHM_HarvestTracker.isMissionCombine(nil, name, key) then
                farm.fleetStats[key] = {
                    name = name,
                    workSeconds = workHours * 3600.0,
                    totalHarvested = totHarvest,
                    totalLost = totLost
                }
            end
            vIdx = vIdx + 1
        end

        -- Yearly Statistics
        local yearKey = farmKey .. ".yearlyStats"
        local yIdx = 0
        farm.yearlyStats = farm.yearlyStats or {}
        while true do
            local sKey = string.format("%s.season(%d)", yearKey, yIdx)
            if not hasXMLProperty(xmlFile, sKey) then break end
            local y = getXMLInt(xmlFile, sKey .. "#year") or 1
            local stat = {
                year = y,
                harvestedLiters = getXMLFloat(xmlFile, sKey .. "#harvested") or 0,
                harvestedMassKg = getXMLFloat(xmlFile, sKey .. "#harvestedMass") or 0,
                harvestedAreaHa = getXMLFloat(xmlFile, sKey .. "#harvestedArea") or 0,
                lostLiters = getXMLFloat(xmlFile, sKey .. "#lost") or 0,
                lossMoney = getXMLFloat(xmlFile, sKey .. "#lossMoney") or 0,
                fuelUsedL = getXMLFloat(xmlFile, sKey .. "#fuelUsedL") or 0,
                sessionDuration = getXMLFloat(xmlFile, sKey .. "#duration") or 0,
                avgSpeedSum = getXMLFloat(xmlFile, sKey .. "#avgSpeedSum") or 0,
                avgSpeedCount = getXMLInt(xmlFile, sKey .. "#avgSpeedCount") or 0,
                avgLoadSum = getXMLFloat(xmlFile, sKey .. "#avgLoadSum") or 0,
                avgLoadCount = getXMLInt(xmlFile, sKey .. "#avgLoadCount") or 0,
                fieldOperations = getXMLInt(xmlFile, sKey .. "#fieldOperations") or 0,
                qualityImpSum = getXMLFloat(xmlFile, sKey .. "#qualityImpSum") or 0,
                qualityCrkSum = getXMLFloat(xmlFile, sKey .. "#qualityCrkSum") or 0,
                qualityVolL = getXMLFloat(xmlFile, sKey .. "#qualityVolL") or 0,
                qualityWetExSum = getXMLFloat(xmlFile, sKey .. "#qualityWetExSum") or 0,
                elevatorQualityDelta = getXMLFloat(xmlFile, sKey .. "#elevatorQualityDelta") or 0,
                gradedSalesCount = getXMLInt(xmlFile, sKey .. "#gradedSalesCount") or 0,
                reasons = {
                    speed = getXMLFloat(xmlFile, sKey .. ".reasons#speed") or 0,
                    settings = getXMLFloat(xmlFile, sKey .. ".reasons#settings") or 0,
                    moisture = getXMLFloat(xmlFile, sKey .. ".reasons#moisture") or 0,
                    wear = getXMLFloat(xmlFile, sKey .. ".reasons#wear") or 0,
                    slope = getXMLFloat(xmlFile, sKey .. ".reasons#slope") or 0
                },
                cropVolumes = {}
            }

            local cIdx = 0
            while true do
                local cKey = string.format("%s.crops.crop(%d)", sKey, cIdx)
                if not hasXMLProperty(xmlFile, cKey) then break end
                local cName = getXMLString(xmlFile, cKey .. "#name")
                local cLit = getXMLFloat(xmlFile, cKey .. "#liters") or 0
                if cName and cName ~= "" and not RHM_HarvestTracker.isNonCropUtilityName(cName) then
                    stat.cropVolumes[cName] = cLit
                end
                cIdx = cIdx + 1
            end

            farm.yearlyStats[y] = stat
            yIdx = yIdx + 1
        end

        -- Season History
        local histKey = farmKey .. ".seasonHistory"
        local hIdx = 0
        farm.seasonHistory = {}
        while true do
            local eKey = string.format("%s.entry(%d)", histKey, hIdx)
            if not hasXMLProperty(xmlFile, eKey) then break end
            local eCrop = getXMLString(xmlFile, eKey .. "#cropName") or "UNKNOWN"
            local eHarv = getXMLFloat(xmlFile, eKey .. "#harvested") or 0
            local eMass = getXMLFloat(xmlFile, eKey .. "#harvestedMass") or 0
            if RHM_HarvestTracker.isStrawCropName(eCrop) then
                eMass = RHM_HarvestTracker.sanitizeStrawMassKg(eHarv, eMass, eCrop)
            end
            table.insert(farm.seasonHistory, {
                year = getXMLInt(xmlFile, eKey .. "#year") or 1,
                fieldId = getXMLInt(xmlFile, eKey .. "#fieldId") or 0,
                isContract = getXMLBool(xmlFile, eKey .. "#isContract") or false,
                cropName = eCrop,
                harvested = eHarv,
                harvestedMassKg = eMass,
                lost = getXMLFloat(xmlFile, eKey .. "#lost") or 0,
                lossMoney = getXMLFloat(xmlFile, eKey .. "#lossMoney") or 0,
                fuelUsed = getXMLFloat(xmlFile, eKey .. "#fuelUsed") or 0,
                sessionDuration = getXMLFloat(xmlFile, eKey .. "#duration") or 0,
                areaHa = getXMLFloat(xmlFile, eKey .. "#areaHa") or 0,
                qualityImpSum = getXMLFloat(xmlFile, eKey .. "#qualityImpSum") or 0,
                qualityCrkSum = getXMLFloat(xmlFile, eKey .. "#qualityCrkSum") or 0,
                qualityVolL = getXMLFloat(xmlFile, eKey .. "#qualityVolL") or 0,
                qualityWetExSum = getXMLFloat(xmlFile, eKey .. "#qualityWetExSum") or 0,
                efficiencyRank = getXMLString(xmlFile, eKey .. "#efficiencyRank") or "A",
                dominantReason = getXMLString(xmlFile, eKey .. "#dominantReason") or "speed",
                machineName = RHM_HarvestTracker.stripHelperSuffix(getXMLString(xmlFile, eKey .. "#machineName") or ""),
                machineKey = getXMLString(xmlFile, eKey .. "#machineKey") or ""
            })
            hIdx = hIdx + 1
        end
        RHM_HarvestTracker.compactUnnamedSeasonHistory(farm.seasonHistory)

        -- Field Stats
        local fieldsKey = farmKey .. ".fieldStats"
        local fIdx = 0
        farm.fieldStats = farm.fieldStats or {}
        while true do
            local fKey = string.format("%s.field(%d)", fieldsKey, fIdx)
            if not hasXMLProperty(xmlFile, fKey) then break end
            local fId = getXMLInt(xmlFile, fKey .. "#fieldId") or 0
            if fId ~= 0 then
                farm.fieldStats[fId] = {
                    fieldId = fId,
                    harvestedLiters = getXMLFloat(xmlFile, fKey .. "#harvested") or 0,
                    harvestedMassKg = getXMLFloat(xmlFile, fKey .. "#harvestedMass") or 0,
                    harvestedAreaHa = getXMLFloat(xmlFile, fKey .. "#harvestedArea") or 0,
                    sessionDuration = getXMLFloat(xmlFile, fKey .. "#duration") or 0,
                    lostLiters = getXMLFloat(xmlFile, fKey .. "#lost") or 0,
                    lossMoney = getXMLFloat(xmlFile, fKey .. "#lossMoney") or 0,
                    fuelUsedL = getXMLFloat(xmlFile, fKey .. "#fuelUsedL") or 0,
                    operationsCount = getXMLInt(xmlFile, fKey .. "#operationsCount") or 0,
                    isContract = getXMLBool(xmlFile, fKey .. "#isContract") or false,
                    lastCropName = getXMLString(xmlFile, fKey .. "#lastCropName") or "--",
                    lastCrop = getXMLString(xmlFile, fKey .. "#lastCropName") or "--",
                    avgSpeedSum = getXMLFloat(xmlFile, fKey .. "#avgSpeedSum") or 0,
                    avgSpeedCount = getXMLInt(xmlFile, fKey .. "#avgSpeedCount") or 0,
                    avgLoadSum = getXMLFloat(xmlFile, fKey .. "#avgLoadSum") or 0,
                    avgLoadCount = getXMLInt(xmlFile, fKey .. "#avgLoadCount") or 0,
                    lastYear = getXMLInt(xmlFile, fKey .. "#lastYear") or 1,
                    qualityImpSum = getXMLFloat(xmlFile, fKey .. "#qualityImpSum") or 0,
                    qualityCrkSum = getXMLFloat(xmlFile, fKey .. "#qualityCrkSum") or 0,
                    qualityVolL = getXMLFloat(xmlFile, fKey .. "#qualityVolL") or 0,
                    qualityWetExSum = getXMLFloat(xmlFile, fKey .. "#qualityWetExSum") or 0,
                    reasons = {
                        speed = getXMLFloat(xmlFile, fKey .. "#reasonSpeed") or 0,
                        settings = getXMLFloat(xmlFile, fKey .. "#reasonSettings") or 0,
                        moisture = getXMLFloat(xmlFile, fKey .. "#reasonMoisture") or 0,
                        wear = getXMLFloat(xmlFile, fKey .. "#reasonWear") or 0,
                        slope = getXMLFloat(xmlFile, fKey .. "#reasonSlope") or 0
                    },
                    cropVolumes = {}
                }

                local cvIdx = 0
                while true do
                    local cKey = string.format("%s.crops.crop(%d)", fKey, cvIdx)
                    if not hasXMLProperty(xmlFile, cKey) then break end
                    local cName = getXMLString(xmlFile, cKey .. "#name")
                    local cLit = getXMLFloat(xmlFile, cKey .. "#liters") or 0
                    if cName and cName ~= "" and not RHM_HarvestTracker.isNonCropUtilityName(cName) then
                        farm.fieldStats[fId].cropVolumes[cName] = cLit
                    end
                    cvIdx = cvIdx + 1
                end

                local sPath = fKey .. ".straw"
                if hasXMLProperty(xmlFile, sPath) then
                    local sHarv = getXMLFloat(xmlFile, sPath .. "#harvested") or 0
                    local sMass = getXMLFloat(xmlFile, sPath .. "#harvestedMass") or 0
                    sMass = RHM_HarvestTracker.sanitizeStrawMassKg(sHarv, sMass, "STRAW")
                    farm.fieldStats[fId].strawStats = {
                        harvestedLiters = sHarv,
                        harvestedMassKg = sMass,
                        harvestedAreaHa = getXMLFloat(xmlFile, sPath .. "#harvestedArea") or 0,
                        lostLiters = getXMLFloat(xmlFile, sPath .. "#lost") or 0,
                        lossMoney = getXMLFloat(xmlFile, sPath .. "#lossMoney") or 0,
                        fuelUsedL = getXMLFloat(xmlFile, sPath .. "#fuelUsedL") or 0,
                        sessionDuration = getXMLFloat(xmlFile, sPath .. "#duration") or 0,
                        operationsCount = getXMLInt(xmlFile, sPath .. "#operationsCount") or 0,
                    }
                end
            end
            fIdx = fIdx + 1
        end

        -- Bootstrap fieldStats from seasonHistory if fieldStats was empty (backward compatibility)
        if next(farm.fieldStats) == nil and farm.seasonHistory and #farm.seasonHistory > 0 then
            for _, entry in ipairs(farm.seasonHistory) do
                local fId = entry.fieldId or 0
                if fId > 0 then
                    local isStrawEntry = RHM_HarvestTracker.isStrawCropName(entry.cropName)
                    local fStat = farm.fieldStats[fId]
                    if not fStat then
                        fStat = {
                            fieldId = fId,
                            harvestedLiters = 0,
                            harvestedMassKg = 0,
                            harvestedAreaHa = 0,
                            sessionDuration = 0,
                            lostLiters = 0,
                            lossMoney = 0,
                            fuelUsedL = 0,
                            operationsCount = 0,
                            isContract = (entry.isContract == true),
                            lastCropName = (not isStrawEntry and entry.cropName) or "--",
                            lastCrop = (not isStrawEntry and entry.cropName) or "--",
                            avgSpeedSum = 0,
                            avgSpeedCount = 0,
                            avgLoadSum = 0,
                            avgLoadCount = 0,
                            lastYear = entry.year or 1,
                            reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                            cropVolumes = {}
                        }
                        farm.fieldStats[fId] = fStat
                    end
                    local entryDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter
                        and RHM_UnitConverter.getCropDensityTonsPerLiter(entry.cropName)) or (isStrawEntry and 0.00018 or 0.00075)
                    local entryMassKg = (entry.harvestedMassKg and entry.harvestedMassKg > 0) and entry.harvestedMassKg
                        or ((entry.harvested or 0) * entryDensity * 1000.0)
                    if isStrawEntry then
                        fStat.strawStats = fStat.strawStats or {
                            harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
                            lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0, operationsCount = 0
                        }
                        local ss = fStat.strawStats
                        ss.harvestedLiters = ss.harvestedLiters + (entry.harvested or 0)
                        ss.harvestedMassKg = ss.harvestedMassKg + entryMassKg
                        ss.harvestedAreaHa = ss.harvestedAreaHa + (entry.areaHa or 0)
                        ss.lostLiters = ss.lostLiters + (entry.lost or 0)
                        ss.lossMoney = ss.lossMoney + (entry.lossMoney or 0)
                        ss.fuelUsedL = ss.fuelUsedL + (entry.fuelUsed or 0)
                        ss.sessionDuration = ss.sessionDuration + (entry.sessionDuration or 0)
                        ss.operationsCount = ss.operationsCount + 1
                    else
                        fStat.harvestedLiters = fStat.harvestedLiters + (entry.harvested or 0)
                        fStat.harvestedMassKg = fStat.harvestedMassKg + entryMassKg
                        fStat.harvestedAreaHa = fStat.harvestedAreaHa + (entry.areaHa or 0)
                        fStat.lostLiters = fStat.lostLiters + (entry.lost or 0)
                        fStat.lossMoney = fStat.lossMoney + (entry.lossMoney or 0)
                        fStat.fuelUsedL = (fStat.fuelUsedL or 0) + (entry.fuelUsed or 0)
                        fStat.sessionDuration = (fStat.sessionDuration or 0) + (entry.sessionDuration or 0)
                        fStat.operationsCount = fStat.operationsCount + 1
                        fStat.reasons = fStat.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                        if entry.dominantReason and (entry.lost or 0) > 0 then
                            local dKey = entry.dominantReason
                            if fStat.reasons[dKey] ~= nil then
                                fStat.reasons[dKey] = fStat.reasons[dKey] + entry.lost
                            else
                                fStat.reasons.speed = fStat.reasons.speed + entry.lost
                            end
                        end
                        if entry.cropName and entry.cropName ~= "UNKNOWN" and entry.cropName ~= "--" then
                            fStat.lastCropName = entry.cropName
                            fStat.lastCrop = entry.cropName
                        end
                    end
                end
            end
        end

        -- Field Clusters
        local clusterKey = farmKey .. ".fieldClusters"
        local clIdx = 0
        farm.fieldClusters = farm.fieldClusters or {}
        farm.fieldClusterMembers = farm.fieldClusterMembers or {}
        while true do
            local cEntryKey = string.format("%s.cluster(%d)", clusterKey, clIdx)
            if not hasXMLProperty(xmlFile, cEntryKey) then break end
            local masterId = getXMLInt(xmlFile, cEntryKey .. "#masterId")
            if masterId and masterId > 0 then
                local realAreaHa = getXMLFloat(xmlFile, cEntryKey .. "#realAreaHa")
                local validMembers = { [masterId] = true }
                local mIdx = 0
                while true do
                    local mEntryKey = string.format("%s.member(%d)", cEntryKey, mIdx)
                    if not hasXMLProperty(xmlFile, mEntryKey) then break end
                    local memberId = getXMLInt(xmlFile, mEntryKey .. "#fieldId")
                    if memberId and memberId > 0 and memberId ~= masterId then
                        validMembers[memberId] = true
                    end
                    mIdx = mIdx + 1
                end
                local memberCount = 0
                for _ in pairs(validMembers) do
                    memberCount = memberCount + 1
                end
                if memberCount > 1 then
                    farm.fieldClusters[masterId] = { members = validMembers, realAreaHa = realAreaHa }
                    for memId, _ in pairs(validMembers) do
                        farm.fieldClusterMembers[memId] = masterId
                    end
                else
                    farm.fieldClusters[masterId] = nil
                    farm.fieldClusterMembers[masterId] = nil
                end
            end
            clIdx = clIdx + 1
        end

        -- Scanned Fields
        local scannedKey = farmKey .. ".scannedFields"
        local sfIdx = 0
        farm.scannedFields = farm.scannedFields or {}
        while true do
            local sEntryKey = string.format("%s.field(%d)", scannedKey, sfIdx)
            if not hasXMLProperty(xmlFile, sEntryKey) then break end
            local masterId = getXMLInt(xmlFile, sEntryKey .. "#masterId")
            if masterId and masterId ~= 0 then
                local membersStr = getXMLString(xmlFile, sEntryKey .. "#members") or ""
                local membersList = {}
                for numStr in string.gmatch(membersStr, "%d+") do
                    local n = tonumber(numStr)
                    if n and n > 0 then table.insert(membersList, n) end
                end
                local crops = {}
                local cIdx = 0
                while true do
                    local cEntryKey = string.format("%s.crop(%d)", sEntryKey, cIdx)
                    if not hasXMLProperty(xmlFile, cEntryKey) then break end
                    local cKey = getXMLString(xmlFile, cEntryKey .. "#key")
                    if cKey and cKey ~= "" then
                        crops[cKey] = {
                            cropName = getXMLString(xmlFile, cEntryKey .. "#cropName") or cKey,
                            totalAreaHa = getXMLFloat(xmlFile, cEntryKey .. "#totalAreaHa") or 0,
                            remainingHa = getXMLFloat(xmlFile, cEntryKey .. "#remainingHa") or 0,
                            cutAreaHa = getXMLFloat(xmlFile, cEntryKey .. "#cutAreaHa") or 0,
                            stateKey = getXMLString(xmlFile, cEntryKey .. "#stateKey") or "growing"
                        }
                    end
                    cIdx = cIdx + 1
                end
                farm.scannedFields[masterId] = {
                    masterFieldId = masterId,
                    memberFieldIds = membersList,
                    realAreaHa = getXMLFloat(xmlFile, sEntryKey .. "#realAreaHa") or 0,
                    baseXmlAreaHa = getXMLFloat(xmlFile, sEntryKey .. "#baseXmlAreaHa") or 0,
                    isContract = getXMLBool(xmlFile, sEntryKey .. "#isContract") == true,
                    isCustom = getXMLBool(xmlFile, sEntryKey .. "#isCustom") == true,
                    scannedYear = getXMLInt(xmlFile, sEntryKey .. "#scannedYear") or 0,
                    scannedDay = getXMLInt(xmlFile, sEntryKey .. "#scannedDay") or 0,
                    scannedPeriod = getXMLInt(xmlFile, sEntryKey .. "#scannedPeriod") or 0,
                    crops = crops,
                    lastScannedMs = 0
                }
            end
            sfIdx = sfIdx + 1
        end

        -- Auto-heal: Ensure unclustered fields have their metrics restored from seasonHistory
        if farm.seasonHistory and #farm.seasonHistory > 0 and farm.fieldStats then
            local needPrimaryHeal = {}
            local needStrawHeal = {}
            for fId, fStat in pairs(farm.fieldStats) do
                if fId > 0 and (not farm.fieldClusterMembers or not farm.fieldClusterMembers[fId]) then
                    if (fStat.harvestedLiters or 0) <= 0 and (fStat.harvestedAreaHa or 0) <= 0 then
                        needPrimaryHeal[fId] = true
                    end
                    if fStat.strawStats == nil then
                        needStrawHeal[fId] = true
                    end
                end
            end
            for _, entry in ipairs(farm.seasonHistory) do
                local fId = entry.fieldId or 0
                local fStat = (fId > 0) and farm.fieldStats[fId] or nil
                if fStat and (fStat.lastYear == nil or fStat.lastYear == 0 or (entry.year or fStat.lastYear) == fStat.lastYear) then
                    local isStrawEntry = RHM_HarvestTracker.isStrawCropName(entry.cropName)
                    local entryDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter
                        and RHM_UnitConverter.getCropDensityTonsPerLiter(entry.cropName)) or (isStrawEntry and 0.00018 or 0.00075)
                    local entryMassKg = (entry.harvestedMassKg and entry.harvestedMassKg > 0) and entry.harvestedMassKg
                        or ((entry.harvested or 0) * entryDensity * 1000.0)
                    if isStrawEntry and needStrawHeal[fId] then
                        fStat.strawStats = fStat.strawStats or {
                            harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
                            lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0, operationsCount = 0
                        }
                        local ss = fStat.strawStats
                        ss.harvestedLiters = ss.harvestedLiters + (entry.harvested or 0)
                        ss.harvestedMassKg = ss.harvestedMassKg + entryMassKg
                        ss.harvestedAreaHa = ss.harvestedAreaHa + (entry.areaHa or 0)
                        ss.lostLiters = ss.lostLiters + (entry.lost or 0)
                        ss.lossMoney = ss.lossMoney + (entry.lossMoney or 0)
                        ss.fuelUsedL = ss.fuelUsedL + (entry.fuelUsed or 0)
                        ss.sessionDuration = ss.sessionDuration + (entry.sessionDuration or 0)
                        ss.operationsCount = ss.operationsCount + 1
                    elseif (not isStrawEntry) and needPrimaryHeal[fId] then
                        local fsCrop = fStat.lastCropName or fStat.lastCrop
                        local cropOk = (fsCrop == nil or fsCrop == "" or fsCrop == "--" or fsCrop == "UNKNOWN")
                            or (entry.cropName == nil or entry.cropName == "" or entry.cropName == "--" or entry.cropName == "UNKNOWN")
                            or (string.upper(tostring(fsCrop)) == string.upper(tostring(entry.cropName)))
                        if cropOk then
                            fStat.harvestedLiters = (fStat.harvestedLiters or 0) + (entry.harvested or 0)
                            fStat.harvestedMassKg = (fStat.harvestedMassKg or 0) + entryMassKg
                            fStat.harvestedAreaHa = (fStat.harvestedAreaHa or 0) + (entry.areaHa or 0)
                            fStat.lostLiters = (fStat.lostLiters or 0) + (entry.lost or 0)
                            fStat.lossMoney = (fStat.lossMoney or 0) + (entry.lossMoney or 0)
                            fStat.fuelUsedL = (fStat.fuelUsedL or 0) + (entry.fuelUsed or 0)
                            fStat.sessionDuration = (fStat.sessionDuration or 0) + (entry.sessionDuration or 0)
                            fStat.operationsCount = (fStat.operationsCount or 0) + 1
                            if entry.cropName and entry.cropName ~= "UNKNOWN" and entry.cropName ~= "--" then
                                fStat.lastCropName = entry.cropName
                                fStat.lastCrop = entry.cropName
                            end
                        end
                    end
                end
            end
        end

        farmIndex = farmIndex + 1
    end

    -- Re-link existing vehicles on the map to their loaded persistent trip odometers (migrating legacy # / _net keys)
    if g_currentMission then
        local vehicles = (g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles) or g_currentMission.vehicles
        if vehicles then
            for _, vehicle in pairs(vehicles) do
                if vehicle and type(vehicle) == "table" and vehicle.spec_rhm_Combine then
                    local farmId = (vehicle.getOwnerFarmId and vehicle:getOwnerFarmId()) or 1
                    local farm = self:getFarmData(farmId)
                    if farm then
                        farm.combineTrips = farm.combineTrips or {}
                        local machineKey = (RHM_HarvestTracker and RHM_HarvestTracker.getMachineKey and RHM_HarvestTracker.getMachineKey(vehicle)) or vehicle.configFileName or
                            (vehicle.getFullName and vehicle:getFullName()) or "Harvester"
                        local existingSpecTrip = vehicle.spec_rhm_Combine.trip
                        local specHasProgress = existingSpecTrip and ((existingSpecTrip.harvestedLiters or 0) > 10 or (existingSpecTrip.harvestedAreaHa or 0) > 0.01)

                        local mTrip = farm.combineTrips[machineKey]
                        if mTrip then
                            mTrip.isActive = false
                            if specHasProgress and (mTrip.harvestedLiters or 0) < (existingSpecTrip.harvestedLiters or 0) * 0.5 and (mTrip.harvestedAreaHa or 0) <= 0.01 then
                                farm.combineTrips[machineKey] = existingSpecTrip
                                mTrip = existingSpecTrip
                            else
                                vehicle.spec_rhm_Combine.trip = mTrip
                            end
                        else
                            -- Legacy migration check (handles plain baseKey, baseKey#nodeId, and baseKey_netN)
                            local foundLegacyKey = nil
                            if vehicle.configFileName and farm.combineTrips[vehicle.configFileName] then
                                foundLegacyKey = vehicle.configFileName
                            else
                                local baseKey = vehicle.configFileName or (vehicle.getFullName and vehicle:getFullName()) or ""
                                for k, _ in pairs(farm.combineTrips) do
                                    if k:sub(1, #baseKey + 1) == (baseKey .. "#") or k:sub(1, #baseKey + 4) == (baseKey .. "_net") then
                                        foundLegacyKey = k
                                        break
                                    end
                                end
                            end

                            if foundLegacyKey and farm.combineTrips[foundLegacyKey] then
                                rhm_log(string.format("[RHM_HarvestTracker] Migrated legacy trip key from '%s' to persistent key '%s'", tostring(foundLegacyKey), tostring(machineKey)))
                                farm.combineTrips[machineKey] = farm.combineTrips[foundLegacyKey]
                                farm.combineTrips[foundLegacyKey] = nil
                                farm.combineTrips[machineKey].isActive = false

                                if farm.fleetStats and farm.fleetStats[foundLegacyKey] then
                                    farm.fleetStats[machineKey] = farm.fleetStats[foundLegacyKey]
                                    farm.fleetStats[foundLegacyKey] = nil
                                end

                                if farm.currentTrip and farm.currentTrip.lastMachineKey == foundLegacyKey then
                                    farm.currentTrip.lastMachineKey = machineKey
                                end

                                mTrip = farm.combineTrips[machineKey]
                                vehicle.spec_rhm_Combine.trip = mTrip
                            elseif specHasProgress then
                                existingSpecTrip.isActive = false
                                farm.combineTrips[machineKey] = existingSpecTrip
                                mTrip = existingSpecTrip
                            elseif farm.currentTrip and (farm.currentTrip.harvestedLiters or 0) > 0 and (farm.currentTrip.lastMachineKey == nil or farm.currentTrip.lastMachineKey
                                == machineKey or (farm.currentTrip.lastMachineKey and (farm.currentTrip.lastMachineKey:find("#%d+$") or farm.currentTrip.lastMachineKey:find("_net%d+$")))) then
                                farm.combineTrips[machineKey] = {
                                    fieldId = farm.currentTrip.fieldId or 0,
                                    cropName = farm.currentTrip.cropName or "--",
                                    fillTypeIndex = farm.currentTrip.fillTypeIndex or FillType.UNKNOWN,
                                    harvestedAreaHa = farm.currentTrip.harvestedAreaHa or 0,
                                    harvestedLiters = farm.currentTrip.harvestedLiters or 0,
                                    harvestedMassKg = farm.currentTrip.harvestedMassKg or 0,
                                    lostLiters = farm.currentTrip.lostLiters or 0,
                                    lossMoney = farm.currentTrip.lossMoney or 0,
                                    fuelUsedL = farm.currentTrip.fuelUsedL or 0,
                                    sessionDuration = farm.currentTrip.sessionDuration or 0,
                                    avgSpeedSum = farm.currentTrip.avgSpeedSum or 0,
                                    avgSpeedCount = farm.currentTrip.avgSpeedCount or 0,
                                    avgLoadSum = farm.currentTrip.avgLoadSum or 0,
                                    avgLoadCount = farm.currentTrip.avgLoadCount or 0,
                                    efficiencyRank = farm.currentTrip.efficiencyRank or RHM_HarvestTracker.RANK_A,
                                    reasons = {
                                        speed = farm.currentTrip.reasons and farm.currentTrip.reasons.speed or 0,
                                        settings = farm.currentTrip.reasons and farm.currentTrip.reasons.settings or 0,
                                        moisture = farm.currentTrip.reasons and farm.currentTrip.reasons.moisture or 0,
                                        wear = farm.currentTrip.reasons and farm.currentTrip.reasons.wear or 0,
                                        slope = farm.currentTrip.reasons and farm.currentTrip.reasons.slope or 0
                                    },
                                    isActive = false
                                }
                                farm.currentTrip.lastMachineKey = machineKey
                                mTrip = farm.combineTrips[machineKey]
                                vehicle.spec_rhm_Combine.trip = mTrip
                            end
                        end

                        -- Guarantee farm.currentTrip and farm.fieldStats stay synchronized with restored machine trips
                        if mTrip and ((mTrip.harvestedLiters or 0) > 10 or (mTrip.harvestedAreaHa or 0) > 0.01) then
                            if farm.currentTrip and (farm.currentTrip.harvestedLiters or 0) <= 10 and (farm.currentTrip.harvestedAreaHa or 0) <= 0.01 then
                                farm.currentTrip.fieldId = mTrip.fieldId or 0
                                farm.currentTrip.cropName = mTrip.cropName or "--"
                                farm.currentTrip.fillTypeIndex = mTrip.fillTypeIndex or FillType.UNKNOWN
                                farm.currentTrip.harvestedAreaHa = mTrip.harvestedAreaHa or 0
                                farm.currentTrip.harvestedLiters = mTrip.harvestedLiters or 0
                                farm.currentTrip.harvestedMassKg = mTrip.harvestedMassKg or 0
                                farm.currentTrip.lostLiters = mTrip.lostLiters or 0
                                farm.currentTrip.lossMoney = mTrip.lossMoney or 0
                                farm.currentTrip.fuelUsedL = mTrip.fuelUsedL or 0
                                farm.currentTrip.sessionDuration = mTrip.sessionDuration or 0
                                farm.currentTrip.efficiencyRank = mTrip.efficiencyRank or RHM_HarvestTracker.RANK_A
                                farm.currentTrip.isContract = mTrip.isContract == true
                                farm.currentTrip.isActive = false
                                farm.currentTrip.lastMachineKey = machineKey
                            end
                            local mfId = ((mTrip.fieldId or 0) > 0) and self:getMasterFieldId(farmId, mTrip.fieldId) or (mTrip.fieldId or 0)
                            if mfId ~= 0 then
                                farm.fieldStats = farm.fieldStats or {}
                                local isStrawTrip = RHM_HarvestTracker.isStrawCropName(mTrip.cropName)
                                local fs = farm.fieldStats[mfId]
                                if not fs then
                                    fs = {
                                        fieldId = mfId,
                                        harvestedLiters = (not isStrawTrip and mTrip.harvestedLiters) or 0,
                                        harvestedMassKg = (not isStrawTrip and mTrip.harvestedMassKg) or 0,
                                        harvestedAreaHa = (not isStrawTrip and mTrip.harvestedAreaHa) or 0,
                                        sessionDuration = (not isStrawTrip and mTrip.sessionDuration) or 0,
                                        lostLiters = (not isStrawTrip and mTrip.lostLiters) or 0,
                                        lossMoney = (not isStrawTrip and mTrip.lossMoney) or 0,
                                        fuelUsedL = (not isStrawTrip and mTrip.fuelUsedL) or 0,
                                        operationsCount = isStrawTrip and 0 or 1,
                                        isContract = mTrip.isContract == true,
                                        lastCropName = (not isStrawTrip and mTrip.cropName) or "--",
                                        lastCrop = (not isStrawTrip and mTrip.cropName) or "--",
                                        lastYear = (curYear > 0 and curYear) or 1,
                                        reasons = (not isStrawTrip and mTrip.reasons) or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                                        cropVolumes = {}
                                    }
                                    if (not isStrawTrip) and mTrip.cropName and mTrip.cropName ~= "--" and mTrip.cropName ~= "UNKNOWN" then
                                        fs.cropVolumes[mTrip.cropName] = mTrip.harvestedLiters or 0
                                    end
                                    farm.fieldStats[mfId] = fs
                                end
                                if isStrawTrip then
                                    local ss = fs.strawStats
                                    if ss == nil or ((ss.harvestedLiters or 0) <= 10 and (ss.harvestedAreaHa or 0) <= 0.01) then
                                        fs.strawStats = {
                                            harvestedLiters = mTrip.harvestedLiters or 0,
                                            harvestedMassKg = mTrip.harvestedMassKg or 0,
                                            harvestedAreaHa = mTrip.harvestedAreaHa or 0,
                                            lostLiters = mTrip.lostLiters or 0,
                                            lossMoney = mTrip.lossMoney or 0,
                                            fuelUsedL = mTrip.fuelUsedL or 0,
                                            sessionDuration = mTrip.sessionDuration or 0,
                                            operationsCount = (ss and (ss.operationsCount or 0) > 0) and ss.operationsCount or 1,
                                        }
                                    end
                                elseif (fs.harvestedLiters or 0) <= 10 and (fs.harvestedAreaHa or 0) <= 0.01 then
                                    fs.harvestedLiters = mTrip.harvestedLiters or 0
                                    fs.harvestedMassKg = mTrip.harvestedMassKg or 0
                                    fs.harvestedAreaHa = mTrip.harvestedAreaHa or 0
                                    fs.sessionDuration = mTrip.sessionDuration or 0
                                    fs.lostLiters = mTrip.lostLiters or 0
                                    fs.lossMoney = mTrip.lossMoney or 0
                                    fs.fuelUsedL = mTrip.fuelUsedL or 0
                                    if mTrip.cropName and mTrip.cropName ~= "--" and mTrip.cropName ~= "UNKNOWN" then
                                        fs.lastCropName = mTrip.cropName
                                        fs.lastCrop = mTrip.cropName
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end
    end
end
