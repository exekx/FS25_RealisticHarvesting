-- EN: Fleet vehicle discovery, ownership/rental classification, cutter width resolution, and table builder.
-- UA: Пошук техніки парку, класифікація власності/оренди, ширина жатки та збір таблиці для RHM_HarvestHistoryFleet.

local safeL10n = RH_UIWidgets.tr

local function getActivePlayerFarmId()
    if RHM_Api and RHM_Api.getActiveFarmId then
        return RHM_Api.getActiveFarmId()
    end
    return 1
end

local function getVehicleRentalState(vehicle)
    if not vehicle then return false, false end
    if RHM_HarvestTracker and RHM_HarvestTracker.getVehicleRentalState then
        return RHM_HarvestTracker.getVehicleRentalState(vehicle)
    end
    local isMission = false
    local isLeased = false
    if VehiclePropertyState ~= nil and vehicle.propertyState ~= nil then
        if vehicle.propertyState == VehiclePropertyState.MISSION then
            isMission = true
        elseif vehicle.propertyState == VehiclePropertyState.LEASED then
            isLeased = true
        end
    end
    if not isMission then
        if vehicle.getIsMissionWork and vehicle:getIsMissionWork() then
            isMission = true
        elseif vehicle.isMissionWork or vehicle.isMissionVehicle then
            isMission = true
        end
    end
    if not isLeased and not isMission then
        if vehicle.getIsLeased and vehicle:getIsLeased() then
            isLeased = true
        elseif vehicle.isLeased then
            isLeased = true
        end
    end
    return isMission, isLeased
end

local function isFarmVehicle(vehicle, farmId)
    if not vehicle or vehicle.isDeleted then return false, false, false end

    local isMission, isLeased = getVehicleRentalState(vehicle)
    local vFarmId = (vehicle.getOwnerFarmId and vehicle:getOwnerFarmId()) or (vehicle.ownerFarmId) or 0

    if isMission then
        -- Active contract / mission vehicle validation for this farm
        if vehicle.mission and vehicle.mission.farmId == farmId then
            return true, true, false
        end
        if g_missionManager and g_missionManager.missions then
            for _, m in pairs(g_missionManager.missions) do
                if m.farmId == farmId and m.vehicles then
                    for _, mv in ipairs(m.vehicles) do
                        if mv == vehicle or (vehicle.rootVehicle and mv == vehicle.rootVehicle) then
                            return true, true, false
                        end
                    end
                end
            end
        end
        if vFarmId == farmId and farmId ~= 0 and (not FarmManager or farmId ~= FarmManager.SPECTATOR_FARM_ID) then
            return true, true, false
        end
        if vehicle.getIsControlled and vehicle:getIsControlled() then
            return true, true, false
        end
        local isMultiplayer = (g_currentMission and g_currentMission.missionDynamicInfo.isMultiplayer) or false
        if not isMultiplayer and farmId == 1 then
            return true, true, false
        end
        return false, false, false
    end

    if vFarmId == 0 or (FarmManager and vFarmId == FarmManager.SPECTATOR_FARM_ID) then
        return false, false, false
    end

    if vFarmId == farmId then
        return true, false, isLeased
    end

    local isMultiplayer = (g_currentMission and g_currentMission.missionDynamicInfo.isMultiplayer) or false
    if not isMultiplayer then
        -- In singleplayer, only vehicles owned by the active farm or currently operated by player belong to fleet
        if vehicle.getIsControlled and vehicle:getIsControlled() then
            return true, false, isLeased
        end
        return (vFarmId == farmId), false, isLeased
    end

    -- In multiplayer:
    if vehicle.getIsControlled and vehicle:getIsControlled() then
        return true, false, isLeased
    end
    if g_currentMission and g_currentMission.accessHandler and g_currentMission.accessHandler.canPlayerAccess then
        if g_currentMission.accessHandler:canPlayerAccess(vehicle) then
            return true, false, isLeased
        end
    end

    return false, false, false
end

local function isHarvesterVehicle(vehicle)
    if not vehicle then return false end

    local isCottonHarvester = (vehicle.spec_cottonHarvester ~= nil)
        or (vehicle.xmlFile and vehicle.xmlFile:hasProperty("vehicle.cottonHarvester"))
        or (vehicle.typeName and vehicle.typeName:lower():find("cotton") ~= nil)
        or (vehicle.configFileName and vehicle.configFileName:lower():find("cotton") ~= nil)

    -- Strictly exclude forage wagons, loader wagons, standalone balers, bale loaders, and windrowers
    if not isCottonHarvester then
        if vehicle.spec_forageWagon ~= nil 
           or vehicle.spec_loaderWagon ~= nil 
           or vehicle.spec_baler ~= nil
           or vehicle.spec_pelletizer ~= nil
           or vehicle.spec_strawHarvestPelletizer ~= nil
           or vehicle.spec_baleShredder ~= nil
           or vehicle.spec_baleWrapper ~= nil
           or vehicle.spec_baleLoader ~= nil
           or vehicle.spec_tedder ~= nil
           or vehicle.spec_windrower ~= nil then
            return false
        end
        if vehicle.typeName then
            local tLower = vehicle.typeName:lower()
            if tLower:find("baler") or tLower:find("pellet") or tLower:find("premos") or tLower:find("baleshredder") or tLower:find("biobaler") then
                return false
            end
        end
    end

    -- Avoid pure standalone cutterbars / headers
    if vehicle.spec_cutter ~= nil and vehicle.spec_motorized == nil and vehicle.spec_drivable == nil and vehicle.spec_fillUnit == nil then
        return false
    end

    -- 1. Direct specialization table check on vehicle
    if vehicle.spec_rhm_Combine ~= nil 
       or vehicle.spec_combine ~= nil 
       or vehicle.spec_forageHarvester ~= nil 
       or vehicle.spec_cottonHarvester ~= nil
       or vehicle.spec_sugarCaneHarvester ~= nil
       or vehicle.spec_grapeHarvester ~= nil
       or vehicle.spec_oliveHarvester ~= nil
       or vehicle.spec_woodHarvester ~= nil then
        return true, vehicle
    end

    -- 2. Base vehicle type specializations check
    if vehicle.specializations then
        if (Combine ~= nil and SpecializationUtil.hasSpecialization(Combine, vehicle.specializations))
           or (ForageHarvester ~= nil and SpecializationUtil.hasSpecialization(ForageHarvester, vehicle.specializations)) then
            return true, vehicle
        end
    end

    -- 3. Attached implements check (e.g. trailed potato/beet harvesters or modular units like NEXCO)
    if vehicle.getAttachedImplements then
        for _, impl in pairs(vehicle:getAttachedImplements()) do
            if impl.object and impl.object ~= vehicle then
                local isImpComb, target = isHarvesterVehicle(impl.object)
                if isImpComb then
                    return true, (target or impl.object)
                end
            end
        end
    end

    -- 4. Store category check (case-insensitive)
    if vehicle.configFileName and g_storeManager and g_storeManager.getItemByXMLFilename then
        local item = g_storeManager:getItemByXMLFilename(vehicle.configFileName)
        if item and item.categoryName then
            local cat = string.lower(tostring(item.categoryName))
            -- Exclude pure headers / cutterbars, trailers, and wagons
            if not cat:find("cutter") and not cat:find("header") and not cat:find("wagon") and not cat:find("trailer") and not cat:find("baler") and not cat:find("mower") then
                if cat:find("combine") or cat:find("forageharvester")
                   or cat:find("beetharvest") or cat:find("potatoharvest") 
                   or cat:find("cottonharvest") or cat:find("grapeharvest") or cat:find("oliveharvest") 
                   or cat:find("caneharvest") or cat:find("carrotharvest") or cat:find("parsnipharvest")
                   or cat:find("woodharvest") or (cat:find("harvester") and not cat:find("foragewagon")) then
                    return true, vehicle
                end
            end
        end
    end

    -- 5. Vehicle typeName check
    if vehicle.typeName then
        local tn = string.lower(tostring(vehicle.typeName))
        if not tn:find("cutter") and not tn:find("header") and not tn:find("wagon") and not tn:find("trailer") and not tn:find("baler") then
            if tn:find("combine") or tn:find("forageharvester") or (tn:find("harvester") and not tn:find("wagon")) then
                return true, vehicle
            end
        end
    end

    return false
end

local function resolveCutterWidth(obj)
    if not obj then return 0 end
    local w = 0
    if obj.spec_cutter and obj.spec_cutter.workingWidth and obj.spec_cutter.workingWidth > 0 then
        w = obj.spec_cutter.workingWidth
    elseif obj.getWorkingWidth then
        w = obj:getWorkingWidth() or 0
    end
    if w == 0 and obj.configFileName and g_storeManager and g_storeManager.getItemByXMLFilename then
        local item = g_storeManager:getItemByXMLFilename(obj.configFileName)
        if item and item.specs and item.specs.workingWidth then
            local rawW = tostring(item.specs.workingWidth)
            local parsed = tonumber(string.match(rawW, "%d+%.?%d*"))
            if parsed and parsed > 0 then w = parsed end
        end
    end
    if w == 0 and obj.spec_workArea and obj.spec_workArea.workAreas then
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

local function getHarvesterWorkingWidth(targetHarv, vehicle)
    local widthM = 0
    local rhmSpec = targetHarv.spec_rhm_Combine or (vehicle and vehicle.spec_rhm_Combine)
    if rhmSpec and rhmSpec.loadCalculator and rhmSpec.loadCalculator.lastHeaderWidth and rhmSpec.loadCalculator.lastHeaderWidth > 0 then
        widthM = rhmSpec.loadCalculator.lastHeaderWidth
    end

    if widthM <= 0 then
        local cutters = nil
        if rhm_Combine and rhm_Combine.getAllAttachedCutters then
            cutters = rhm_Combine.getAllAttachedCutters(targetHarv)
        elseif targetHarv.spec_combine and targetHarv.spec_combine.attachedCutters then
            cutters = targetHarv.spec_combine.attachedCutters
        end
        if cutters then
            for cutter, _ in pairs(cutters) do
                local cw = resolveCutterWidth(cutter)
                if cw > widthM then widthM = cw end
            end
        end
    end

    if widthM <= 0 and targetHarv.getAttachedImplements then
        for _, imp in pairs(targetHarv:getAttachedImplements()) do
            local obj = imp.object
            if obj then
                local cw = resolveCutterWidth(obj)
                if cw > widthM then widthM = cw end
                if obj.getAttachedImplements then
                    for _, subImp in pairs(obj:getAttachedImplements()) do
                        if subImp.object then
                            local scw = resolveCutterWidth(subImp.object)
                            if scw > widthM then widthM = scw end
                        end
                    end
                end
            end
        end
    end

    if widthM <= 0 and vehicle and vehicle.getAttachedImplements and vehicle ~= targetHarv then
        for _, imp in pairs(vehicle:getAttachedImplements()) do
            local obj = imp.object
            if obj then
                local cw = resolveCutterWidth(obj)
                if cw > widthM then widthM = cw end
            end
        end
    end

    if widthM <= 0 then
        widthM = resolveCutterWidth(targetHarv)
    end
    if widthM <= 0 and vehicle and vehicle ~= targetHarv then
        widthM = resolveCutterWidth(vehicle)
    end

    return widthM
end

local function getAllVehicles()
    local list = {}
    local seen = {}

    local function addFrom(source)
        if type(source) == "table" then
            for _, v in pairs(source) do
                if type(v) == "table" and not seen[v] then
                    if v.getOwnerFarmId or v.rootNode or v.typeName or v.isVehicle then
                        seen[v] = true
                        table.insert(list, v)
                    end
                end
            end
        end
    end

    if g_currentMission then
        if g_currentMission.vehicleSystem then
            if g_currentMission.vehicleSystem.getVehicles then
                addFrom(g_currentMission.vehicleSystem:getVehicles())
            elseif g_currentMission.vehicleSystem.vehicles then
                addFrom(g_currentMission.vehicleSystem.vehicles)
            end
        end
        if g_currentMission.vehicles then
            addFrom(g_currentMission.vehicles)
        end
        if g_currentMission.controlledVehicle then
            local cv = g_currentMission.controlledVehicle
            if not seen[cv] then
                seen[cv] = true
                table.insert(list, cv)
            end
        end
        if g_missionManager and g_missionManager.missions then
            for _, m in pairs(g_missionManager.missions) do
                if m.vehicles then
                    addFrom(m.vehicles)
                end
            end
        end
    end

    return list
end

function RHM_HarvestHistoryFleet:updateTables()
    local farmId = getActivePlayerFarmId()

    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local farm = tracker and tracker:getFarmData(farmId)
    if tracker and tracker.pruneMissionFleetStats then
        tracker:pruneMissionFleetStats(farmId)
    end
    local fleetStats = (farm and farm.fleetStats) or {}

    self.fleetData = {}
    local rawFleet = {}
    local seenVehicles = {}
    local modelCount = {}

    -- Scan live vehicles in the world across FS25 vehicleSystem and mission tables
    local allVehicles = getAllVehicles()
    for _, vehicle in ipairs(allVehicles) do
        local isAllowed, isMission, isLeased = isFarmVehicle(vehicle, farmId)
        if vehicle and isAllowed and not seenVehicles[vehicle] then
            local isCombine, targetHarv = isHarvesterVehicle(vehicle)
            targetHarv = targetHarv or vehicle
            if isCombine and not seenVehicles[targetHarv] then
                    seenVehicles[vehicle] = true
                    seenVehicles[targetHarv] = true
                    local hMis, hLea = getVehicleRentalState(targetHarv)
                    isMission = isMission or hMis
                    isLeased = isLeased or hLea
                    local rawName = (targetHarv.getName and targetHarv:getName())
                                 or (vehicle.getName and vehicle:getName())
                                 or (targetHarv.getFullName and targetHarv:getFullName())
                                 or (vehicle.getFullName and vehicle:getFullName())
                                 or "Harvester"
                    local stripSuffix = (RHM_HarvestTracker and RHM_HarvestTracker.stripHelperSuffix) or function(s) return s end
                    local baseName = stripSuffix(rawName)
                    local machineKey = (RHM_HarvestTracker and RHM_HarvestTracker.getMachineKey and RHM_HarvestTracker.getMachineKey(targetHarv or vehicle)) or vehicle.configFileName or baseName

                    -- Disambiguation for multiple vehicles of the same model
                    modelCount[baseName] = (modelCount[baseName] or 0) + 1
                    local license = (targetHarv.getLicensePlateText and targetHarv:getLicensePlateText())
                                 or (vehicle.getLicensePlateText and vehicle:getLicensePlateText())
                    local machineName = baseName
                    if license and license ~= "" then
                        machineName = string.format("%s (%s)", baseName, license)
                    elseif modelCount[baseName] > 1 then
                        machineName = string.format("%s #%d", baseName, modelCount[baseName])
                    end

                    -- Driver status & entered detection
                    local isEntered = (vehicle.getIsEntered and vehicle:getIsEntered())
                                   or (targetHarv.getIsEntered and targetHarv:getIsEntered())
                                   or (vehicle.rootVehicle and vehicle.rootVehicle.getIsEntered and vehicle.rootVehicle:getIsEntered())
                                   or (targetHarv.rootVehicle and targetHarv.rootVehicle.getIsEntered and targetHarv.rootVehicle:getIsEntered())
                                   or (vehicle.spec_enterable and vehicle.spec_enterable.isEntered)
                                   or (targetHarv.spec_enterable and targetHarv.spec_enterable.isEntered) or false

                    local isControlled = isEntered 
                                      or (vehicle.getIsControlled and vehicle:getIsControlled()) 
                                      or (targetHarv.getIsControlled and targetHarv:getIsControlled())

                    local isMotorRunning = false
                    if vehicle.getIsMotorStarted and vehicle:getIsMotorStarted() then
                        isMotorRunning = true
                    elseif targetHarv.getIsMotorStarted and targetHarv:getIsMotorStarted() then
                        isMotorRunning = true
                    elseif vehicle.spec_motorized and vehicle.spec_motorized.isMotorStarted then
                        isMotorRunning = true
                    elseif targetHarv.spec_motorized and targetHarv.spec_motorized.isMotorStarted then
                        isMotorRunning = true
                    end

                    local isThresherOn = ((vehicle.getIsTurnedOn and vehicle:getIsTurnedOn()) or (targetHarv.getIsTurnedOn and targetHarv:getIsTurnedOn())) or false
                    local isTurnedOn = isThresherOn or isMotorRunning

                    local isAiActive = false
                    if rhm_Combine and rhm_Combine.isAiWorkerActive then
                        isAiActive = rhm_Combine.isAiWorkerActive(vehicle) or rhm_Combine.isAiWorkerActive(targetHarv)
                    else
                        isAiActive = (vehicle.getIsAIActive and vehicle:getIsAIActive()) or (targetHarv.getIsAIActive and targetHarv:getIsAIActive())
                    end

                    local driverStr = (g_i18n and g_i18n:hasText("rhm_driver_parked") and g_i18n:getText("rhm_driver_parked")) or "Parked"
                    if isAiActive then
                        local isCp = (vehicle.getIsCpActive and vehicle:getIsCpActive()) 
                                  or (vehicle.cp and (vehicle.cp.isDriving or vehicle.cp.isFieldWorkActive))
                                  or (targetHarv.getIsCpActive and targetHarv:getIsCpActive())
                        if isCp then
                            driverStr = (g_i18n and g_i18n:hasText("rhm_driver_cp_ai") and g_i18n:getText("rhm_driver_cp_ai")) or "AI Worker"
                        else
                            driverStr = (g_i18n and g_i18n:hasText("rhm_driver_hired_ai") and g_i18n:getText("rhm_driver_hired_ai")) or "AI Worker"
                        end
                    elseif isControlled then
                        local playerName = nil
                        local candVehicles = { vehicle, targetHarv, (vehicle and vehicle.rootVehicle), (targetHarv and targetHarv.rootVehicle) }
                        for _, v in ipairs(candVehicles) do
                            if v and type(v) == "table" and ((v.getIsControlled and v:getIsControlled()) or (v.getIsEntered and v:getIsEntered()) or (v.spec_enterable and
                                (v.spec_enterable.isControlled or v.spec_enterable.isEntered))) then
                                -- 1. GIANTS native Enterable:getControllerName() (works on host, dedicated server, and multiplayer clients)
                                if v.getControllerName then
                                    local cName = v:getControllerName()
                                    if cName and type(cName) == "string" and cName ~= "" then
                                        playerName = cName
                                        break
                                    end
                                end
                                -- 2. v.spec_enterable.player object
                                if v.spec_enterable and v.spec_enterable.player then
                                    local p = v.spec_enterable.player
                                    if p.getNickname then
                                        local pName = p:getNickname()
                                        if pName and pName ~= "" then
                                            playerName = pName
                                            break
                                        end
                                    elseif p.nickname and p.nickname ~= "" then
                                        playerName = p.nickname
                                        break
                                    end
                                end
                                -- 3. Local player currently entered in this vehicle
                                if v.getIsEntered and v:getIsEntered() then
                                    if g_currentMission and g_currentMission.player and g_currentMission.player.getNickname then
                                        local localName = g_currentMission.player:getNickname()
                                        if localName and localName ~= "" then
                                            playerName = localName
                                            break
                                        end
                                    end
                                    if g_gameSettings and g_gameSettings.getValue then
                                        local settName = g_gameSettings:getValue("nickname")
                                        if settName and settName ~= "" then
                                            playerName = settName
                                            break
                                        end
                                    end
                                end
                            end
                        end

                        if playerName and playerName ~= "" then
                            driverStr = playerName
                        else
                            driverStr = (g_i18n and g_i18n:hasText("rhm_driver_player") and g_i18n:getText("rhm_driver_player")) or "Player"
                        end
                    elseif isTurnedOn then
                        driverStr = (g_i18n and g_i18n:hasText("rhm_driver_idle_on") and g_i18n:getText("rhm_driver_idle_on")) or "Running (Idle)"
                    end

                    -- Machine trip resolution from vehicle spec or isolated tracker entry
                    local mTrip = (targetHarv and targetHarv.spec_rhm_Combine and targetHarv.spec_rhm_Combine.trip)
                               or (vehicle and vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine.trip)
                    if not mTrip and farm and farm.combineTrips then
                        mTrip = farm.combineTrips[machineKey]
                    end
                    if not mTrip and isControlled and farm and farm.currentTrip then
                        mTrip = farm.currentTrip
                    end

                    -- Field location & status
                    local fieldStr = safeL10n("rhm_field_yard", "Yard / Base")
                    local onField = false
                    local isOwnedLand = false
                    local checkNode = vehicle.rootNode or targetHarv.rootNode
                    local fId, fmlId = 0, 0
                    if checkNode then
                        local wx, _, wz = getWorldTranslation(checkNode)
                        if RHM_HarvestTracker and RHM_HarvestTracker.getFieldAtWorldPosition then
                            _, fId, fmlId = RHM_HarvestTracker.getFieldAtWorldPosition(wx, wz, targetHarv or vehicle)
                        end
                    end

                    if fId and fId > 0 then
                        onField = true
                        fieldStr = string.format(safeL10n("rhm_field_format", "Field %d"), fId)
                    elseif fId and fId < 0 then
                        onField = true
                        fieldStr = string.format(safeL10n("rhm_map_field_custom_fmt", "Custom Field #%d"), math.abs(fId))
                    else
                        onField = false
                        isOwnedLand = false
                        if fmlId and fmlId > 0 and g_farmlandManager and g_farmlandManager.getFarmlandOwner then
                            isOwnedLand = (g_farmlandManager:getFarmlandOwner(fmlId) == farmId)
                        end
                        if isOwnedLand then
                            fieldStr = safeL10n("rhm_field_yard", "Yard / Base")
                        else
                            fieldStr = safeL10n("rhm_field_transit", "In Transit")
                        end
                    end

                    local speedKmh = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or (targetHarv.getLastSpeed and targetHarv:getLastSpeed()) or 0

                    -- Check cutter active attachment state
                    local hasCutterOn = false
                    local cutters = nil
                    if rhm_Combine and rhm_Combine.getAllAttachedCutters then
                        cutters = rhm_Combine.getAllAttachedCutters(targetHarv)
                    elseif targetHarv.spec_combine and targetHarv.spec_combine.attachedCutters then
                        cutters = targetHarv.spec_combine.attachedCutters
                    end
                    if cutters then
                        for cutter, _ in pairs(cutters) do
                            if cutter.getIsTurnedOn and cutter:getIsTurnedOn() then
                                hasCutterOn = true
                                break
                            end
                        end
                    end
                    if not hasCutterOn and vehicle.getAttachedImplements then
                        for _, impl in pairs(vehicle:getAttachedImplements()) do
                            if impl.object and impl.object.getIsTurnedOn and impl.object:getIsTurnedOn() and impl.object.spec_cutter then
                                hasCutterOn = true
                                break
                            end
                        end
                    end

                    local rhmSpec = targetHarv.spec_rhm_Combine or vehicle.spec_rhm_Combine
                    local liveTph = (rhmSpec and rhmSpec.data and rhmSpec.data.tonPerHour) or (rhmSpec and rhmSpec.loadCalculator and rhmSpec.loadCalculator.tonPerHour) or 0
                    local liveAvgTph = (rhmSpec and rhmSpec.loadCalculator and rhmSpec.loadCalculator.avgTonPerHour) or 0

                    -- Real-time Activity Status
                    local statusText = ""
                    local statusCode = ""
                    local isCutting = false
                    if liveTph > 0.5 or liveAvgTph > 0.5 then
                        isCutting = true
                    elseif rhmSpec and rhmSpec.lastRawArea and rhmSpec.lastRawArea > 0 then
                        isCutting = true
                    elseif targetHarv.spec_combine and targetHarv.spec_combine.lastArea and targetHarv.spec_combine.lastArea > 0 then
                        isCutting = true
                    elseif hasCutterOn and (isThresherOn or isAiActive) and speedKmh > 0.5 and onField then
                        isCutting = true
                    end

                    -- If actively harvesting, vehicle is operating on field
                    if isCutting then
                        if not onField or (fId <= 0) then
                            onField = true
                            if mTrip and mTrip.fieldId and mTrip.fieldId > 0 then
                                fId = mTrip.fieldId
                                fieldStr = string.format((g_i18n and g_i18n:hasText("rhm_field_format") and g_i18n:getText("rhm_field_format")) or "Field %d", fId)
                            elseif fmlId and fmlId > 0 then
                                fId = fmlId
                                fieldStr = string.format((g_i18n and g_i18n:hasText("rhm_field_format") and g_i18n:getText("rhm_field_format")) or "Field %d", fId)
                            end
                        end
                        statusText = (g_i18n and g_i18n:hasText("rhm_status_harvesting") and g_i18n:getText("rhm_status_harvesting")) or "Harvesting"
                        statusCode = "HARVESTING"
                    elseif onField and isTurnedOn and speedKmh <= 0.5 then
                        statusText = (g_i18n and g_i18n:hasText("rhm_status_on_field_idle") and g_i18n:getText("rhm_status_on_field_idle")) or "On Field (Idling)"
                        statusCode = "IDLE"
                    elseif onField and not isTurnedOn then
                        statusText = (g_i18n and g_i18n:hasText("rhm_status_on_field_stopped") and g_i18n:getText("rhm_status_on_field_stopped")) or "On Field (Stopped)"
                        statusCode = "PARKED"
                    elseif onField and speedKmh > 0.5 then
                        statusText = (g_i18n and g_i18n:hasText("rhm_status_in_transit") and g_i18n:getText("rhm_status_in_transit")) or "In Transit"
                        statusCode = "TRANSIT"
                    elseif not onField and speedKmh > 0.5 then
                        statusText = (g_i18n and g_i18n:hasText("rhm_status_in_transit") and g_i18n:getText("rhm_status_in_transit")) or "In Transit"
                        statusCode = "TRANSIT"
                    elseif not onField and isTurnedOn then
                        if isOwnedLand then
                            statusText = (g_i18n and g_i18n:hasText("rhm_status_idle_yard") and g_i18n:getText("rhm_status_idle_yard")) or "At Base (Idling)"
                        else
                            statusText = (g_i18n and g_i18n:hasText("rhm_status_idle_offbase") and g_i18n:getText("rhm_status_idle_offbase")) or "Idling"
                        end
                        statusCode = "IDLE"
                    elseif isControlled then
                        statusText = (g_i18n and g_i18n:hasText("rhm_status_in_cab") and g_i18n:getText("rhm_status_in_cab")) or "Occupied"
                        statusCode = "OCCUPIED"
                    else
                        if isOwnedLand then
                            statusText = (g_i18n and g_i18n:hasText("rhm_status_parked_yard") and g_i18n:getText("rhm_status_parked_yard")) or "Parked at Base"
                        else
                            statusText = (g_i18n and g_i18n:hasText("rhm_status_parked_offbase") and g_i18n:getText("rhm_status_parked_offbase")) or "Parked"
                        end
                        statusCode = "PARKED"
                    end

                    -- Header working width
                    local widthM = getHarvesterWorkingWidth(targetHarv, vehicle)

                    -- Grain tank level & Fill Type resolution
                    local fillUnitIndex = (targetHarv.spec_combine and targetHarv.spec_combine.fillUnitIndex) or 1
                    local fillLevel = 0
                    local capacity = 0
                    local tankFillType = FillType.UNKNOWN
                    local bestUnitIdx = fillUnitIndex

                    local function scanFillUnits(veh)
                        if not veh then return end
                        if veh.spec_combine and veh.spec_combine.fillUnitIndex then
                            local cIdx = veh.spec_combine.fillUnitIndex
                            local cCap = (veh.getFillUnitCapacity and veh:getFillUnitCapacity(cIdx)) or 0
                            if cCap > 0 then
                                bestUnitIdx = cIdx
                                capacity = cCap
                                fillLevel = (veh.getFillUnitFillLevel and veh:getFillUnitFillLevel(cIdx)) or 0
                                tankFillType = (veh.getFillUnitFillType and veh:getFillUnitFillType(cIdx)) or FillType.UNKNOWN
                                return
                            end
                        end
                        if veh.getFillUnits then
                            local fillUnits = veh:getFillUnits()
                            if fillUnits then
                                for idx = 1, #fillUnits do
                                    local cap = (veh.getFillUnitCapacity and veh:getFillUnitCapacity(idx)) or 0
                                    local ft = (veh.getFillUnitFillType and veh:getFillUnitFillType(idx)) or FillType.UNKNOWN
                                    local isDiesel = (FillType and (ft == FillType.DIESEL or ft == FillType.DEF or ft == FillType.AIR))
                                    if cap > capacity and not isDiesel then
                                        bestUnitIdx = idx
                                        capacity = cap
                                        fillLevel = (veh.getFillUnitFillLevel and veh:getFillUnitFillLevel(idx)) or 0
                                        tankFillType = ft
                                    end
                                end
                            end
                        elseif veh.getFillUnitFillLevel and veh.getFillUnitCapacity then
                            local cap = veh:getFillUnitCapacity(fillUnitIndex) or 0
                            if cap > capacity then
                                bestUnitIdx = fillUnitIndex
                                capacity = cap
                                fillLevel = veh:getFillUnitFillLevel(fillUnitIndex) or 0
                                tankFillType = (veh.getFillUnitFillType and veh:getFillUnitFillType(fillUnitIndex)) or FillType.UNKNOWN
                            end
                        end
                    end

                    scanFillUnits(targetHarv)
                    if capacity <= 0 and vehicle ~= targetHarv then
                        scanFillUnits(vehicle)
                    end
                    if capacity <= 0 and targetHarv.getAttachedImplements then
                        for _, imp in pairs(targetHarv:getAttachedImplements()) do
                            if imp.object and imp.object ~= targetHarv then
                                scanFillUnits(imp.object)
                                if capacity > 0 then break end
                            end
                        end
                    end

                    local tankPct = (capacity > 0) and ((fillLevel / capacity) * 100.0) or 0

                    -- Multi-source Crop Resolution
                    local cropStr = "--"

                    -- 1. Direct from grain tank contents if tank has grain
                    if fillLevel > 0 and tankFillType and tankFillType ~= FillType.UNKNOWN and g_fillTypeManager then
                        local ftDesc = g_fillTypeManager:getFillTypeByIndex(tankFillType)
                        if ftDesc and ftDesc.title and ftDesc.title ~= "" then
                            cropStr = ftDesc.title
                        end
                    end

                    -- 2. Direct from machine's active or recent trip in harvest tracker (already resolved in mTrip)
                    if not mTrip and farm and farm.combineTrips then
                        mTrip = farm.combineTrips[machineKey]
                    end

                    if cropStr == "--" and mTrip then
                        if mTrip.cropName and mTrip.cropName ~= "UNKNOWN" and mTrip.cropName ~= "--" and mTrip.cropName ~= "" then
                            if g_fillTypeManager then
                                local ftDesc = g_fillTypeManager:getFillTypeByName(mTrip.cropName)
                                if ftDesc and ftDesc.title then
                                    cropStr = ftDesc.title
                                else
                                    cropStr = mTrip.cropName
                                end
                            else
                                cropStr = mTrip.cropName
                            end
                        elseif mTrip.fillTypeIndex and mTrip.fillTypeIndex ~= FillType.UNKNOWN and g_fillTypeManager then
                            local ftDesc = g_fillTypeManager:getFillTypeByIndex(mTrip.fillTypeIndex)
                            if ftDesc and ftDesc.title then
                                cropStr = ftDesc.title
                            end
                        end
                    end

                    -- 3. Live RHM combine spec
                    if cropStr == "--" and rhmSpec and rhmSpec.lastFillType and rhmSpec.lastFillType ~= FillType.UNKNOWN and g_fillTypeManager then
                        local ftDesc = g_fillTypeManager:getFillTypeByIndex(rhmSpec.lastFillType)
                        if ftDesc and ftDesc.title then cropStr = ftDesc.title end
                    end

                    -- 4. Combine fruit type specification (converted to fillType title)
                    if cropStr == "--" and targetHarv.spec_combine and targetHarv.spec_combine.lastValidInputFruitType then
                        local fruitType = targetHarv.spec_combine.lastValidInputFruitType
                        if fruitType and fruitType ~= FruitType.UNKNOWN and g_fruitTypeManager then
                            local ftIdx = g_fruitTypeManager:getFillTypeIndexByFruitTypeIndex(fruitType)
                            if ftIdx and ftIdx ~= FillType.UNKNOWN and g_fillTypeManager then
                                local ftDesc = g_fillTypeManager:getFillTypeByIndex(ftIdx)
                                if ftDesc and ftDesc.title then cropStr = ftDesc.title end
                            end
                        end
                    end

                    -- 5. Field fruit type at combine position if positioned on a field
                    if cropStr == "--" and onField and checkNode then
                        local wx, _, wz = getWorldTranslation(checkNode)
                        local fruitType = nil
                        if FSDensityMapUtil and FSDensityMapUtil.getFieldFruitTypeAtWorldPos then
                            fruitType = FSDensityMapUtil.getFieldFruitTypeAtWorldPos(wx, wz)
                        end
                        if fruitType and fruitType ~= FruitType.UNKNOWN and g_fruitTypeManager then
                            local ftIdx = g_fruitTypeManager:getFillTypeIndexByFruitTypeIndex(fruitType)
                            if ftIdx and ftIdx ~= FillType.UNKNOWN and g_fillTypeManager then
                                local ftDesc = g_fillTypeManager:getFillTypeByIndex(ftIdx)
                                if ftDesc and ftDesc.title then cropStr = ftDesc.title end
                            end
                        end
                    end

                    -- 6. Last valid fill type stored in the fill unit even if currently empty
                    if cropStr == "--" and targetHarv.spec_fillUnit and targetHarv.spec_fillUnit.fillUnits then
                        local fu = targetHarv.spec_fillUnit.fillUnits[bestUnitIdx]
                        if fu and fu.lastValidFillType and fu.lastValidFillType ~= FillType.UNKNOWN and g_fillTypeManager then
                            local ftDesc = g_fillTypeManager:getFillTypeByIndex(fu.lastValidFillType)
                            if ftDesc and ftDesc.title then cropStr = ftDesc.title end
                        end
                    end

                    -- Telemetry metrics
                    local engineLoad = (rhmSpec and rhmSpec.data and rhmSpec.data.load and (rhmSpec.data.load / 100.0))
                                    or (rhmSpec and rhmSpec.loadCalculator and rhmSpec.loadCalculator.engineLoad) or 0
                    if engineLoad == 0 and vehicle.spec_motorized and vehicle.spec_motorized.motor then
                        if vehicle.spec_motorized.actualLoadPercentage then
                            engineLoad = vehicle.spec_motorized.actualLoadPercentage
                        elseif vehicle.spec_motorized.motor.lastMotorRpmPercentage then
                            engineLoad = vehicle.spec_motorized.motor.lastMotorRpmPercentage
                        end
                    end
                    local cropLoss = (rhmSpec and rhmSpec.data and rhmSpec.data.cropLoss)
                                  or (rhmSpec and rhmSpec.loadCalculator and rhmSpec.loadCalculator.cropLoss) or 0
                    local tonPerHour = (rhmSpec and rhmSpec.data and rhmSpec.data.tonPerHour)
                                    or (rhmSpec and rhmSpec.loadCalculator and rhmSpec.loadCalculator:getTonPerHour()) or 0
                    local currentYield = (rhmSpec and rhmSpec.data and rhmSpec.data.yield)
                                      or (rhmSpec and rhmSpec.loadCalculator and rhmSpec.loadCalculator.currentYield) or 0
                    local lastYield = (rhmSpec and rhmSpec.data and rhmSpec.data.lastValidYield)
                                    or (rhmSpec and rhmSpec.loadCalculator and rhmSpec.loadCalculator.lastValidYield) or 0
                    local damage = (targetHarv.getDamageAmount and targetHarv:getDamageAmount())
                        or (vehicle.getDamageAmount and vehicle:getDamageAmount()) or 0

                    -- Tracker cumulative records for this specific machine instance
                    local stat = fleetStats[machineKey] or {}
                    local totalHarvestedL = stat.totalHarvested or 0
                    local totalLostL = stat.totalLost or 0

                    -- Check combineTrips if mTrip has higher numbers
                    if mTrip then
                        if (mTrip.harvestedLiters or 0) > totalHarvestedL then
                            totalHarvestedL = mTrip.harvestedLiters
                        end
                        if (mTrip.lostLiters or 0) > totalLostL then
                            totalLostL = mTrip.lostLiters
                        end
                    end

                    -- If combine has grain in tank, it has harvested at least this volume
                    if fillLevel > totalHarvestedL then
                        totalHarvestedL = fillLevel
                    end

                    local avgYield = 0
                    if mTrip and mTrip.harvestedAreaHa and mTrip.harvestedAreaHa > 0.01 and totalHarvestedL > 0 then
                        local cDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and RHM_UnitConverter.getCropDensityTonsPerLiter(mTrip.fillTypeIndex or
                            mTrip.cropName)) or 0.00075
                        local massKg = mTrip.harvestedMassKg or (totalHarvestedL * cDensity * 1000.0)
                        avgYield = (massKg * 0.001) / mTrip.harvestedAreaHa
                    elseif farm and farm.currentTrip and farm.currentTrip.harvestedAreaHa and farm.currentTrip.harvestedAreaHa > 0.01 and (farm.currentTrip.lastMachineKey ==
                        machineKey or isControlled) then
                        local cDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and
                            RHM_UnitConverter.getCropDensityTonsPerLiter(farm.currentTrip.fillTypeIndex or farm.currentTrip.cropName)) or 0.00075
                        avgYield = ((farm.currentTrip.harvestedMassKg or (farm.currentTrip.harvestedLiters * cDensity * 1000.0)) * 0.001) / farm.currentTrip.harvestedAreaHa
                    end

                    local totalBio = totalHarvestedL + totalLostL
                    local fleetLossPct = (totalBio > 0 and totalLostL > 0) and ((totalLostL / totalBio) * 100.0) or cropLoss
                    local rank = RHM_HarvestTracker.calculateEfficiencyRank(fleetLossPct)
                    local workSecs = (stat and stat.workSeconds) or 0
                    if mTrip and (mTrip.sessionDuration or 0) > workSecs then
                        workSecs = mTrip.sessionDuration
                    end
                    if rhmSpec and rhmSpec.trip and (rhmSpec.trip.workSeconds or 0) > workSecs then
                        workSecs = rhmSpec.trip.workSeconds
                    end
                    local opHours = workSecs / 3600.0

                    local resolvedFillTypeIdx = (mTrip and mTrip.fillTypeIndex and mTrip.fillTypeIndex ~= FillType.UNKNOWN and mTrip.fillTypeIndex)
                        or (rhmSpec and rhmSpec.lastFillType and rhmSpec.lastFillType ~= FillType.UNKNOWN and rhmSpec.lastFillType)
                        or nil
                    local resolvedRawCrop = (mTrip and mTrip.cropName and mTrip.cropName ~= "--" and mTrip.cropName ~= "UNKNOWN" and mTrip.cropName) or nil
                    local resolvedHarvMassKg = (mTrip and mTrip.harvestedMassKg and mTrip.harvestedMassKg > 0 and mTrip.harvestedMassKg) or nil

                    table.insert(rawFleet, {
                        vehicle = vehicle,
                        isSold = false,
                        isMission = isMission,
                        isLeased = isLeased,
                        machineKey = machineKey,
                        name = machineName,
                        field = fieldStr,
                        crop = cropStr,
                        rawCropName = resolvedRawCrop,
                        fillTypeIndex = resolvedFillTypeIdx,
                        harvestedMassKg = resolvedHarvMassKg,
                        driver = driverStr,
                        status = statusText,
                        statusCode = statusCode,
                        cutterWidth = widthM,
                        fillLevel = fillLevel,
                        capacity = capacity,
                        tankPct = tankPct,
                        speed = speedKmh,
                        throughput = tonPerHour,
                        totalHarvestedL = totalHarvestedL,
                        totalLostL = totalLostL,
                        currentYield = currentYield,
                        lastYield = lastYield,
                        avgYield = avgYield,
                        hours = opHours,
                        workSeconds = workSecs,
                        engineLoad = engineLoad,
                        cropLoss = fleetLossPct,
                        rank = rank,
                        damage = damage
                    })

                end
            end
        end

    -- Incorporate offline stored fleet stats for SOLD/ARCHIVED farm combines (strictly excluding contract/mission and leased machines)
    local stripSuffix = (RHM_HarvestTracker and RHM_HarvestTracker.stripHelperSuffix) or function(s) return s end
    for mKey, v in pairs(fleetStats) do
        local mName = stripSuffix(v.name or "Harvester")
        local cleanMKey = stripSuffix(mKey)
        local isMission = (RHM_HarvestTracker and RHM_HarvestTracker.isMissionCombine and RHM_HarvestTracker.isMissionCombine(nil, mName, mKey)) or v.isMission or false
        local isLeased = v.isLeased or v.isRental or false
        if not isMission and not isLeased then
            local alreadyListed = false
            for _, entry in ipairs(rawFleet) do
                local entryCleanName = stripSuffix(entry.name)
                local entryCleanKey = stripSuffix(entry.machineKey)
                if not entry.isSold and (entry.machineKey == mKey or entry.name == mName or entryCleanName == mName or entryCleanKey == cleanMKey) then
                    alreadyListed = true
                    break
                end
            end

            if not alreadyListed then
                local totalBio = (v.totalHarvested or 0) + (v.totalLost or 0)
                local lossPct = (totalBio > 0) and (((v.totalLost or 0) / totalBio) * 100.0) or 0
                local rank = RHM_HarvestTracker.calculateEfficiencyRank(lossPct)

                local soldBadge = (g_i18n and g_i18n:hasText("rhm_field_sold") and g_i18n:getText("rhm_field_sold")) or "[Sold]"
                local soldDriver = (g_i18n and g_i18n:hasText("rhm_driver_sold") and g_i18n:getText("rhm_driver_sold")) or "Decommissioned"
                local soldStatus = (g_i18n and g_i18n:hasText("rhm_status_sold") and g_i18n:getText("rhm_status_sold")) or "Sold (Archived)"

                table.insert(rawFleet, {
                    vehicle = nil,
                    isSold = true,
                    isMission = false,
                    isLeased = false,
                    machineKey = mKey,
                    name = mName,
                    field = soldBadge,
                    crop = "--",
                    driver = soldDriver,
                    status = soldStatus,
                    statusCode = "SOLD",
                    cutterWidth = 0,
                    fillLevel = 0,
                    capacity = 0,
                    tankPct = 0,
                    speed = 0,
                    throughput = 0,
                    totalHarvestedL = v.totalHarvested or 0,
                    totalLostL = v.totalLost or 0,
                    currentYield = 0,
                    hours = (v.workSeconds or 0) / 3600.0,
                    engineLoad = 0,
                    cropLoss = lossPct,
                    rank = rank,
                    damage = 0
                })
            end
        end
    end

    -- Count active vs sold combines
    local activeCount = 0
    local soldCount = 0
    for _, entry in ipairs(rawFleet) do
        if entry.isSold then
            soldCount = soldCount + 1
        else
            activeCount = activeCount + 1
        end
    end
    self.activeCombinesCount = activeCount
    self.soldCombinesCount = soldCount
    self.rawFleetData = rawFleet

    -- Filter according to active mode ("active", "all", "sold")
    self.fleetData = {}
    local mode = self.fleetFilterMode or "active"
    for _, entry in ipairs(rawFleet) do
        if mode == "active" then
            if not entry.isSold then
                table.insert(self.fleetData, entry)
            end
        elseif mode == "sold" then
            if entry.isSold then
                table.insert(self.fleetData, entry)
            end
        else -- "all"
            table.insert(self.fleetData, entry)
        end
    end

    -- Sort: In "all" mode, active combines come first, followed by sold combines. Within each group, sort by name.
    table.sort(self.fleetData, function(a, b)
        if a.isSold ~= b.isSold then
            return not a.isSold
        end
        return a.name < b.name
    end)

    if #self.fleetData == 0 then
        local emptyMsg = (g_i18n and g_i18n:hasText("rhm_fleet_no_combines") and g_i18n:getText("rhm_fleet_no_combines")) or "No Harvesters Found"
        if mode == "sold" then
            emptyMsg = (g_i18n and g_i18n:hasText("rhm_fleet_no_sold_combines") and g_i18n:getText("rhm_fleet_no_sold_combines")) or "No Sold Harvesters in Archive"
        end
        table.insert(self.fleetData, {
            name = emptyMsg,
            field = "--",
            crop = "--",
            driver = "--",
            status = "--",
            cutterWidth = 0,
            fillLevel = 0,
            capacity = 0,
            tankPct = 0,
            speed = 0,
            throughput = 0,
            totalHarvestedL = 0,
            totalLostL = 0,
            currentYield = 0,
            hours = 0,
            engineLoad = 0,
            cropLoss = 0,
            rank = "A",
            damage = 0,
            isEmpty = true
        })
    end

    -- Auto-select the combine the player is currently sitting in
    local playerCombine = RHM_HarvestTracker and RHM_HarvestTracker.findPlayerEnteredCombine and RHM_HarvestTracker.findPlayerEnteredCombine()
    local playerIndex = nil
    if playerCombine then
        local pKey = RHM_HarvestTracker and RHM_HarvestTracker.getMachineKey and RHM_HarvestTracker.getMachineKey(playerCombine)
        for idx, entry in ipairs(self.fleetData) do
            if entry.vehicle == playerCombine or (entry.vehicle and playerCombine and entry.vehicle.rootVehicle == playerCombine.rootVehicle) or (pKey and entry.machineKey == pKey) then
                playerIndex = idx
                break
            end
        end
    end

    if self._needsInitialAutoSelect then
        self._needsInitialAutoSelect = false
        if playerIndex then
            self.selectedIndex = playerIndex
        elseif self.selectedIndex > #self.fleetData or self.selectedIndex < 1 then
            self.selectedIndex = 1
        end
    elseif self.selectedIndex > #self.fleetData or self.selectedIndex < 1 then
        self.selectedIndex = 1
    end

    self:updateFilterUI()
    self:updateSelectedCardData()

    if self.fleetTable then
        self.fleetTable:reloadData()
    end
end
