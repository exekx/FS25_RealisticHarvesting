-- EN: Combine fleet discovery, mission/rental tracking, helper-suffix normalization,
--     persistent machine keys, and fuel tank fillUnit lookup.
-- UA: Реєстр комбайнів, оренда/контракти, ключі машин та пошук паливного бака.

RH_FleetRegistry = {}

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

function RHM_HarvestTracker:onVehiclesChanged()
    self.needsFleetPrune = true
end

---Periodic update on server to broadcast stats
