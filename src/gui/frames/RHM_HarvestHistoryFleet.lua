-- ============================================================================
-- RHM_HarvestHistoryFleet.lua
-- Realistic Harvesting Mod - Combine Fleet Telemetry & Season History Frame
-- ============================================================================

RHM_HarvestHistoryFleet = {}
local HarvestHistoryFleet_mt = Class(RHM_HarvestHistoryFleet, TabbedMenuFrameElement)

local function safeL10n(key, fallback)
    if g_i18n and g_i18n.hasText and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback or ""
end

function RHM_HarvestHistoryFleet.new(l18n)
    local self = TabbedMenuFrameElement.new(nil, HarvestHistoryFleet_mt)
    self.l18n = l18n
    self.fleetData = {}
    self.rawFleetData = {}
    self.fleetFilterMode = "active" -- "active" (default), "all", "sold"
    self.activeCombinesCount = 0
    self.soldCombinesCount = 0
    self.historyData = {}
    self.selectedIndex = 1
    self.selectedSeasonIndex = nil
    self.seasonYearList = {}
    self.viewMode = "fleet" -- "fleet" or "history"
    return self
end

function RHM_HarvestHistoryFleet:initialize()
end

function RHM_HarvestHistoryFleet:onGuiSetupFinished()
    RHM_HarvestHistoryFleet:superClass().onGuiSetupFinished(self)

    if self.fleetTable then
        self.fleetTable:setDataSource(self)
        self.fleetTable:setDelegate(self)
    end

    if self.historyTable then
        self.historyTable:setDataSource(self)
        self.historyTable:setDelegate(self)
    end
end

function RHM_HarvestHistoryFleet:onFrameOpen()
    RHM_HarvestHistoryFleet:superClass().onFrameOpen(self)
    self._needsInitialAutoSelect = true
    self:updateData()
end

function RHM_HarvestHistoryFleet:updateData()
    self:updateFilterUI()
    self:updateTables()
end

function RHM_HarvestHistoryFleet:onFrameClose()
    RHM_HarvestHistoryFleet:superClass().onFrameClose(self)
    self.refreshTimer = 0
end

function RHM_HarvestHistoryFleet:update(dt)
    RHM_HarvestHistoryFleet:superClass().update(self, dt)
    self.refreshTimer = (self.refreshTimer or 0) + dt
    if self.refreshTimer >= 1000 then
        self.refreshTimer = 0
        self:updateTables()
    end
end

function RHM_HarvestHistoryFleet:onClickSubTabFleet()
    self.viewMode = "fleet"
    self:updateViewModeUI()
    self:updateTables()
end

function RHM_HarvestHistoryFleet:onClickSubTabHistory()
    self.viewMode = "history"
    self:updateViewModeUI()
    self:updateHistoryData()
end

function RHM_HarvestHistoryFleet:updateViewModeUI()
    local isFleet = (self.viewMode == "fleet")
    if self.fleetPanel then self.fleetPanel:setVisible(isFleet) end
    if self.historyPanel then self.historyPanel:setVisible(not isFleet) end
    if self.fleetFilterBar then self.fleetFilterBar:setVisible(isFleet) end

    -- Visual button highlight feedback (dedicated fixed-size subtab profiles)
    if self.btnSubTabFleet and self.btnSubTabFleet.applyProfile then
        self.btnSubTabFleet:applyProfile(isFleet and "rhmSubTabFleetActive" or "rhmSubTabFleet")
    end
    if self.btnSubTabHistory and self.btnSubTabHistory.applyProfile then
        self.btnSubTabHistory:applyProfile(isFleet and "rhmSubTabHistory" or "rhmSubTabHistoryActive")
    end
    if isFleet then
        self:updateFilterUI()
    end
end

function RHM_HarvestHistoryFleet:updateFilterUI()
    local mode = self.fleetFilterMode or "active"
    if self.btnFilterActive and self.btnFilterActive.applyProfile then
        self.btnFilterActive:applyProfile(mode == "active" and "rhmSubTabFilterActive" or "rhmSubTabFilter")
        if self.btnFilterActive.setSelected then
            self.btnFilterActive:setSelected(mode == "active")
        end
    end
    if self.btnFilterAll and self.btnFilterAll.applyProfile then
        self.btnFilterAll:applyProfile(mode == "all" and "rhmSubTabFilterActive" or "rhmSubTabFilter")
        if self.btnFilterAll.setSelected then
            self.btnFilterAll:setSelected(mode == "all")
        end
    end
    if self.btnFilterSold and self.btnFilterSold.applyProfile then
        self.btnFilterSold:applyProfile(mode == "sold" and "rhmSubTabFilterActive" or "rhmSubTabFilter")
        if self.btnFilterSold.setSelected then
            self.btnFilterSold:setSelected(mode == "sold")
        end
    end
end

function RHM_HarvestHistoryFleet:onClickFilterActive()
    if self.fleetFilterMode == "active" then return end
    self.fleetFilterMode = "active"
    self.selectedIndex = 1
    self:updateFilterUI()
    self:updateTables()
end

function RHM_HarvestHistoryFleet:onClickFilterAll()
    if self.fleetFilterMode == "all" then return end
    self.fleetFilterMode = "all"
    self.selectedIndex = 1
    self:updateFilterUI()
    self:updateTables()
end

function RHM_HarvestHistoryFleet:onClickFilterSold()
    if self.fleetFilterMode == "sold" then return end
    self.fleetFilterMode = "sold"
    self.selectedIndex = 1
    self:updateFilterUI()
    self:updateTables()
end

-- ============================================================================
-- FLEET TELEMETRY DATA COLLECTION
-- ============================================================================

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

function RHM_HarvestHistoryFleet:updateSelectedCardData()
    local entry = self.fleetData[self.selectedIndex] or self.fleetData[1]
    if not entry then return end

    local sys = (RHM_UnitConverter and RHM_UnitConverter.getActiveSystem and RHM_UnitConverter.getActiveSystem()) or 1
    local isLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss)

    -- Machine Switcher Header
    local titleStr = ""
    if entry.isEmpty then
        titleStr = entry.name
    elseif entry.isSold then
        local soldTag = (g_i18n and g_i18n:hasText("rhm_field_sold") and g_i18n:getText("rhm_field_sold")) or "[SOLD]"
        titleStr = string.format("[%d/%d]  %s  %s", self.selectedIndex, #self.fleetData, entry.name, soldTag)
    elseif entry.isMission then
        local badge = (g_i18n and g_i18n:hasText("rhm_fleet_badge_mission") and g_i18n:getText("rhm_fleet_badge_mission")) or "[Contract]"
        titleStr = string.format("[%d/%d]  %s  %s", self.selectedIndex, #self.fleetData, entry.name, badge)
    elseif entry.isLeased then
        local badge = (g_i18n and g_i18n:hasText("rhm_fleet_badge_leased") and g_i18n:getText("rhm_fleet_badge_leased")) or "[Leased]"
        titleStr = string.format("[%d/%d]  %s  %s", self.selectedIndex, #self.fleetData, entry.name, badge)
    else
        titleStr = string.format("[%d/%d]  %s", self.selectedIndex, #self.fleetData, entry.name)
    end
    if self.selectedCombineTitle then self.selectedCombineTitle:setText(titleStr) end

    -- Counter text on right of header band
    local countStr = ""
    local mode = self.fleetFilterMode or "active"
    if mode == "active" then
        local lbl = (g_i18n and g_i18n:hasText("rhm_fleet_total_count_active") and g_i18n:getText("rhm_fleet_total_count_active")) or "Active Harvesters"
        countStr = string.format("%s: %d", lbl, self.activeCombinesCount or #self.fleetData)
    elseif mode == "sold" then
        local lbl = (g_i18n and g_i18n:hasText("rhm_fleet_total_count_sold") and g_i18n:getText("rhm_fleet_total_count_sold")) or "Sold Harvesters"
        countStr = string.format("%s: %d", lbl, self.soldCombinesCount or #self.fleetData)
    else
        local lblAll = (g_i18n and g_i18n:hasText("rhm_fleet_total_count") and g_i18n:getText("rhm_fleet_total_count")) or "Total"
        local lblAct = (g_i18n and g_i18n:hasText("rhm_filter_active") and g_i18n:getText("rhm_filter_active")) or "Active"
        local lblSold = (g_i18n and g_i18n:hasText("rhm_filter_sold") and g_i18n:getText("rhm_filter_sold")) or "Sold"
        local totalCount = (self.activeCombinesCount or 0) + (self.soldCombinesCount or 0)
        countStr = string.format("%s: %d  (%s: %d | %s: %d)", lblAll, totalCount, lblAct, self.activeCombinesCount or 0, lblSold, self.soldCombinesCount or 0)
    end
    if self.fleetCountText then self.fleetCountText:setText(countStr) end

    -- CARD 1: Status & Field
    if self.card1FieldNumber then self.card1FieldNumber:setText(entry.field or "--") end
    if self.card1CropType then self.card1CropType:setText(entry.crop or "--") end
    if self.card1DriverText then self.card1DriverText:setText(entry.driver or "--") end
    if self.card1CutterWidth then
        if not entry.isSold and entry.cutterWidth and entry.cutterWidth > 0 then
            self.card1CutterWidth:setText(RHM_UnitConverter.formatWidth(entry.cutterWidth, sys))
        else
            self.card1CutterWidth:setText("--")
        end
    end
    if self.card1GrainTank then
        if not entry.isSold and entry.capacity and entry.capacity > 0 then
            local cropSuffix = (entry.crop and entry.crop ~= "--") and (" " .. entry.crop) or ""
            self.card1GrainTank:setText(string.format("%.0f L (%.0f%%)%s", entry.fillLevel or 0, entry.tankPct or 0, cropSuffix))
        else
            self.card1GrainTank:setText("--")
        end
    end

    -- CARD 2: Performance & Harvest
    if self.card2SpeedText then
        if entry.isSold then
            self.card2SpeedText:setText("--")
        else
            self.card2SpeedText:setText(RHM_UnitConverter.formatSpeed(entry.speed or 0, sys))
        end
    end
    if self.card2ThroughputText then
        if entry.isSold then
            self.card2ThroughputText:setText("--")
        else
            self.card2ThroughputText:setText(RHM_UnitConverter.formatProductivity(entry.throughput or 0, sys, entry.fillTypeIndex))
        end
    end
    if self.card2HarvestedText then
        local harvTons
        if entry.harvestedMassKg and entry.harvestedMassKg > 0 then
            harvTons = entry.harvestedMassKg * 0.001
        else
            local densityKey = entry.fillTypeIndex or entry.rawCropName or entry.crop
            local density = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and RHM_UnitConverter.getCropDensityTonsPerLiter(densityKey)) or 0.00075
            harvTons = (entry.totalHarvestedL or 0) * density
        end
        self.card2HarvestedText:setText(RHM_UnitConverter.formatMass(harvTons, sys, entry.fillTypeIndex))
    end
    if self.card2YieldText then
        if not entry.isSold and entry.currentYield and entry.currentYield > 0.01 then
            self.card2YieldText:setText(RHM_UnitConverter.formatYield(entry.currentYield, sys, entry.fillTypeIndex))
        elseif not entry.isSold and entry.lastYield and entry.lastYield > 0.01 then
            self.card2YieldText:setText(RHM_UnitConverter.formatYield(entry.lastYield, sys, entry.fillTypeIndex))
        elseif not entry.isSold and entry.avgYield and entry.avgYield > 0.01 then
            self.card2YieldText:setText(RHM_UnitConverter.formatYield(entry.avgYield, sys, entry.fillTypeIndex))
        else
            self.card2YieldText:setText("--")
        end
    end
    if self.card2OperatingHours then
        local wSec = entry.workSeconds or ((entry.hours or 0) * 3600.0)
        if wSec < 3600 then
            local mins = math.floor(wSec / 60.0)
            local secs = math.floor(wSec % 60)
            self.card2OperatingHours:setText(string.format("%d min %02d s", mins, secs))
        else
            self.card2OperatingHours:setText(string.format("%.1f h", wSec / 3600.0))
        end
    end

    -- CARD 3: Load & Losses
    if self.card3EngineLoad then
        if entry.isSold then
            self.card3EngineLoad:setText("--")
            RHM_UIColors.applyTextColor(self.card3EngineLoad, RHM_UIColors.GRAY)
        else
            self.card3EngineLoad:setText(string.format("%.0f%%", (entry.engineLoad or 0) * 100.0))
            RHM_UIColors.applyTextColor(self.card3EngineLoad, RHM_UIColors.getLoadColor(entry.engineLoad))
        end
    end
    if self.card3LossPct then
        if isLossEnabled then
            local lp = entry.cropLoss or 0
            self.card3LossPct:setText(string.format("%.2f%%", lp))
            RHM_UIColors.applyTextColor(self.card3LossPct, RHM_UIColors.getLossColor(lp))
        else
            self.card3LossPct:setText("OFF")
            RHM_UIColors.applyTextColor(self.card3LossPct, RHM_UIColors.GRAY)
        end
    end
    if self.card3LossVolume then
        if isLossEnabled then
            local density = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and RHM_UnitConverter.getCropDensityTonsPerLiter(entry.crop or entry.fillTypeIndex)) or 0.00075
            local lostTons = (entry.totalLostL or 0) * density
            self.card3LossVolume:setText(RHM_UnitConverter.formatMass(lostTons, sys))
            RHM_UIColors.applyTextColor(self.card3LossVolume, RHM_UIColors.getLossColor(entry.cropLoss))
        else
            self.card3LossVolume:setText("--")
            RHM_UIColors.applyTextColor(self.card3LossVolume, RHM_UIColors.GRAY)
        end
    end
    if self.card3RankText then
        local rank = isLossEnabled and (entry.rank or "A") or "A"
        self.card3RankText:setText(string.format("[%s]", rank))
        RHM_UIColors.applyTextColor(self.card3RankText, RHM_UIColors.getRankColor(rank))
    end
    if self.card3WearText then
        if entry.isSold then
            self.card3WearText:setText("--")
            RHM_UIColors.applyTextColor(self.card3WearText, RHM_UIColors.GRAY)
        else
            local dmg = entry.damage or 0
            self.card3WearText:setText(string.format("%.0f%%", dmg * 100.0))
            RHM_UIColors.applyTextColor(self.card3WearText, RHM_UIColors.getWearColor(dmg))
        end
    end
end

function RHM_HarvestHistoryFleet:onClickPrevCombine()
    if #self.fleetData <= 1 then return end
    self.selectedIndex = self.selectedIndex - 1
    if self.selectedIndex < 1 then
        self.selectedIndex = #self.fleetData
    end
    self:updateSelectedCardData()
    if self.fleetTable and self.fleetTable.setSelectedIndex then
        self.fleetTable:setSelectedIndex(self.selectedIndex)
    end
end

function RHM_HarvestHistoryFleet:onClickNextCombine()
    if #self.fleetData <= 1 then return end
    self.selectedIndex = self.selectedIndex + 1
    if self.selectedIndex > #self.fleetData then
        self.selectedIndex = 1
    end
    self:updateSelectedCardData()
    if self.fleetTable and self.fleetTable.setSelectedIndex then
        self.fleetTable:setSelectedIndex(self.selectedIndex)
    end
end

-- ============================================================================
-- SEASON HISTORY DATA COLLECTION & 3-CARD DASHBOARD
-- ============================================================================

function RHM_HarvestHistoryFleet:onClickPrevSeason()
    if not self.seasonYearList or #self.seasonYearList <= 1 then return end
    self.selectedSeasonIndex = self.selectedSeasonIndex - 1
    if self.selectedSeasonIndex < 1 then
        self.selectedSeasonIndex = #self.seasonYearList
    end
    self:updateHistoryData()
end

function RHM_HarvestHistoryFleet:onClickNextSeason()
    if not self.seasonYearList or #self.seasonYearList <= 1 then return end
    self.selectedSeasonIndex = self.selectedSeasonIndex + 1
    if self.selectedSeasonIndex > #self.seasonYearList then
        self.selectedSeasonIndex = 1
    end
    self:updateHistoryData()
end

function RHM_HarvestHistoryFleet:updateHistoryData()
    local farmId = getActivePlayerFarmId()

    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local farm = tracker and tracker:getFarmData(farmId)
    local rawHistory = (farm and farm.seasonHistory) or {}

    self.seasonYearList = (tracker and tracker.getAvailableYears and tracker:getAvailableYears(farmId)) or { 1, "ALL" }

    local currentYear = 1
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear then
        currentYear = g_currentMission.environment.currentYear
    end

    if self.selectedSeasonIndex == nil or self.selectedSeasonIndex > #self.seasonYearList or self.selectedSeasonIndex < 1 then
        self.selectedSeasonIndex = 1
        for idx, y in ipairs(self.seasonYearList) do
            if tonumber(y) == currentYear then
                self.selectedSeasonIndex = idx
                break
            end
        end
    end

    local selectedYear = self.seasonYearList[self.selectedSeasonIndex]
    local summary = tracker and tracker.getSeasonSummary and tracker:getSeasonSummary(farmId, selectedYear)
    if not summary then
        summary = {
            year = selectedYear or "ALL",
            isAllTime = (selectedYear == "ALL"),
            isCurrent = false,
            harvestedAreaHa = 0,
            avgYield = 0,
            harvestedTons = 0,
            throughput = 0,
            topCropsText = "--",
            lostTons = 0,
            lossPct = 0,
            lossMoney = 0,
            efficiencyRank = "A",
            dominantReason = "speed",
            avgSpeed = 0,
            avgLoad = 0,
            sessionDuration = 0,
            fieldOperations = 0
        }
    end

    -- Header Title
    local titleStr = ""
    if summary.isAllTime then
        titleStr = string.format("[%d/%d]  %s", self.selectedSeasonIndex, #self.seasonYearList, g_i18n:getText("rhm_season_all_time") or "All Seasons (All-Time)")
    else
        local suffix = summary.isCurrent and (" " .. (g_i18n:getText("rhm_season_current_suffix") or "[Current]")) or ""
        local sName = string.format(g_i18n:getText("rhm_season_format") or "Season %d (Year %d)", selectedYear, selectedYear)
        titleStr = string.format("[%d/%d]  %s%s", self.selectedSeasonIndex, #self.seasonYearList, sName, suffix)
    end
    if self.selectedSeasonTitle then self.selectedSeasonTitle:setText(titleStr) end

    local sys = (RHM_UnitConverter and RHM_UnitConverter.getActiveSystem and RHM_UnitConverter.getActiveSystem()) or 1
    local isLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss)

    local opLabel = g_i18n:getText("rhm_season_operations") or "Operations"
    local countStr = string.format("%s: %d  |  %s", opLabel, summary.fieldOperations or 0, RHM_UnitConverter.formatArea(summary.harvestedAreaHa or 0, sys))
    if self.seasonSummaryCountText then self.seasonSummaryCountText:setText(countStr) end

    -- CARD 1: Season Harvest & Area
    if self.seasonCardArea then self.seasonCardArea:setText(RHM_UnitConverter.formatArea(summary.harvestedAreaHa or 0, sys)) end
    if self.seasonCardYield then self.seasonCardYield:setText(RHM_UnitConverter.formatYield(summary.avgYield or 0, sys)) end
    if self.seasonCardHarvestVolume then
        self.seasonCardHarvestVolume:setText(RHM_UnitConverter.formatMass(summary.harvestedTons or 0, sys))
    end
    if self.seasonCardThroughput then self.seasonCardThroughput:setText(RHM_UnitConverter.formatProductivity(summary.throughput or 0, sys)) end
    if self.seasonCardTopCrops then self.seasonCardTopCrops:setText(summary.topCropsText or "--") end

    -- CARD 2: Season Losses & Finances
    if self.seasonCardLossVolume then
        if isLossEnabled then
            self.seasonCardLossVolume:setText(RHM_UnitConverter.formatMass(summary.lostTons or 0, sys))
            RHM_UIColors.applyTextColor(self.seasonCardLossVolume, RHM_UIColors.getLossColor(summary.lossPct or 0))
        else
            self.seasonCardLossVolume:setText("--")
            RHM_UIColors.applyTextColor(self.seasonCardLossVolume, RHM_UIColors.GRAY)
        end
    end
    if self.seasonCardLossPercent then
        if isLossEnabled then
            self.seasonCardLossPercent:setText(string.format("%.2f%%", summary.lossPct or 0))
            RHM_UIColors.applyTextColor(self.seasonCardLossPercent, RHM_UIColors.getLossColor(summary.lossPct or 0))
        else
            self.seasonCardLossPercent:setText("OFF")
            RHM_UIColors.applyTextColor(self.seasonCardLossPercent, RHM_UIColors.GRAY)
        end
    end

    local moneyStr = "-$0"
    if isLossEnabled then
        if g_i18n and g_i18n.formatMoney then
            moneyStr = "-" .. g_i18n:formatMoney(summary.lossMoney or 0, nil, true, true)
        else
            moneyStr = string.format("-$%.0f", summary.lossMoney or 0)
        end
    end
    if self.seasonCardLossMoney then
        self.seasonCardLossMoney:setText(moneyStr)
        RHM_UIColors.applyTextColor(self.seasonCardLossMoney, (isLossEnabled and (summary.lossMoney or 0) > 0) and RHM_UIColors.RED or RHM_UIColors.WHITE)
    end
    if self.seasonCardEfficiencyRank then
        local rk = isLossEnabled and (summary.efficiencyRank or "A") or "A"
        self.seasonCardEfficiencyRank:setText(string.format("[%s]", rk))
        RHM_UIColors.applyTextColor(self.seasonCardEfficiencyRank, RHM_UIColors.getRankColor(rk))
    end

    local reasonKey = "rhm_cause_" .. tostring(summary.dominantReason or "speed")
    if (not isLossEnabled) or ((summary.lostTons or 0) <= 0.001) then
        reasonKey = "rhm_cause_none"
    end
    local reasonName = (g_i18n and g_i18n:hasText(reasonKey) and g_i18n:getText(reasonKey)) or summary.dominantReason or "speed"
    if self.seasonCardDominantCause then self.seasonCardDominantCause:setText(reasonName) end

    -- CARD 3: Season Performance & Working Time
    if self.seasonCardAvgSpeed then
        self.seasonCardAvgSpeed:setText(RHM_UnitConverter.formatSpeed(summary.avgSpeed or 0, sys))
    end
    if self.seasonCardAvgLoad then
        self.seasonCardAvgLoad:setText(string.format("%.0f%%", summary.avgLoad or 0))
        RHM_UIColors.applyTextColor(self.seasonCardAvgLoad, RHM_UIColors.getLoadColor((summary.avgLoad or 0) / 100.0))
    end

    local totalSecs = math.floor(summary.sessionDuration or 0)
    local hrs = math.floor(totalSecs / 3600)
    local mins = math.floor((totalSecs % 3600) / 60)
    local durStr = string.format("%02d:%02d", hrs, mins)
    if self.seasonCardDuration then self.seasonCardDuration:setText(durStr) end
    if self.seasonCardOperations then self.seasonCardOperations:setText(tostring(summary.fieldOperations or 0)) end

    local statusText = ""
    if summary.isAllTime then
        statusText = g_i18n:getText("rhm_season_all_time_status") or "All-Time History"
    elseif summary.isCurrent then
        statusText = g_i18n:getText("rhm_season_active_status") or "Active Season"
    else
        statusText = g_i18n:getText("rhm_season_archived_status") or "Archived Season"
    end
    if self.seasonCardStatusText then self.seasonCardStatusText:setText(statusText) end

    -- Table Entries Filtering
    self.historyData = {}
    for _, rec in ipairs(rawHistory) do
        local recYear = rec.year or 1
        local include = summary.isAllTime or (recYear == tonumber(selectedYear))
        if include then
            local area = rec.areaHa or 0
            local harvL = rec.harvested or 0
            local lostL = isLossEnabled and (rec.lost or 0) or 0
            local money = isLossEnabled and (rec.lossMoney or 0) or 0
            local cDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and RHM_UnitConverter.getCropDensityTonsPerLiter(rec.cropName)) or 0.00075
            local harvT = (rec.harvestedMassKg and rec.harvestedMassKg > 0) and (rec.harvestedMassKg * 0.001) or (harvL * cDensity)
            local yieldTha = (area > 0.001) and (harvT / area) or 0

            local bioVol = harvL + lostL
            local lossPct = (isLossEnabled and bioVol > 0) and ((lostL / bioVol) * 100.0) or 0

            local fieldLabel = "--"
            if rec.fieldId and rec.fieldId > 0 then
                fieldLabel = string.format(g_i18n:getText("rhm_field_format") or "Field %d", rec.fieldId)
                if rec.isContract then
                    local contractText = (g_i18n and g_i18n:hasText("rhm_contract_tag")) and g_i18n:getText("rhm_contract_tag") or "(Contract)"
                    fieldLabel = fieldLabel .. " " .. contractText
                end
            end

            local rowMoney = "-$0"
            if isLossEnabled and money > 0 then
                if g_i18n and g_i18n.formatMoney then
                    rowMoney = "-" .. g_i18n:formatMoney(money, nil, true, true)
                else
                    rowMoney = string.format("-$%.0f", money)
                end
            end

            local cropDisplay = rec.cropName or "UNKNOWN"
            if g_fillTypeManager and cropDisplay ~= "UNKNOWN" and cropDisplay ~= "--" then
                local ft = g_fillTypeManager:getFillTypeByName(cropDisplay)
                if ft and ft.title and ft.title ~= "" then
                    cropDisplay = ft.title
                end
            end

            table.insert(self.historyData, {
                year = string.format("Y%d", recYear),
                field = fieldLabel,
                crop = cropDisplay,
                area = RHM_UnitConverter.formatArea(area, sys),
                harvested = string.format("%s (%.0f L)", RHM_UnitConverter.formatMass(harvT, sys), harvL),
                yield = RHM_UnitConverter.formatYield(yieldTha, sys),
                loss = isLossEnabled and string.format("%.2f%%", lossPct) or "OFF",
                lossPct = isLossEnabled and lossPct or nil,
                lossMoney = money,
                money = rowMoney
            })
        end
    end

    if #self.historyData == 0 then
        -- If season has aggregate data from yearlyStats, generate summary breakdown rows from cropVolumes
        if (summary.harvestedAreaHa and summary.harvestedAreaHa > 0.01) or (summary.harvestedLiters and summary.harvestedLiters > 50) then
            local yTag = string.format("Y%s", tostring(selectedYear or 1))
            local sumFieldLabel = (g_i18n and g_i18n:hasText("rhm_fields_all_overview") and g_i18n:getText("rhm_fields_all_overview")) or "[*] Farm Overview"
            local totalL = summary.harvestedLiters or 0
            local lostL = isLossEnabled and (summary.lostLiters or 0) or 0
            local money = isLossEnabled and (summary.lossMoney or 0) or 0
            local bioVol = totalL + lostL
            local lossPct = (isLossEnabled and bioVol > 0) and ((lostL / bioVol) * 100.0) or 0
            local rowMoney = "-$0"
            if isLossEnabled and money > 0 then
                if g_i18n and g_i18n.formatMoney then
                    rowMoney = "-" .. g_i18n:formatMoney(money, nil, true, true)
                else
                    rowMoney = string.format("-$%.0f", money)
                end
            end

            local hasCrops = false
            if summary.cropVolumes then
                for cName, cVol in pairs(summary.cropVolumes) do
                    if cVol > 10 then
                        hasCrops = true
                        local cDensity = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityTonsPerLiter and RHM_UnitConverter.getCropDensityTonsPerLiter(cName)) or 0.00075
                        local cTons = cVol * cDensity
                        local cDisplay = cName
                        if g_fillTypeManager then
                            local ft = g_fillTypeManager:getFillTypeByName(cName)
                            if ft and ft.title and ft.title ~= "" then
                                cDisplay = ft.title
                            end
                        end
                        local propArea = (totalL > 0) and (summary.harvestedAreaHa * (cVol / totalL)) or 0
                        local cYield = (propArea > 0.001) and (cTons / propArea) or (summary.avgYield or 0)

                        table.insert(self.historyData, {
                            year = yTag,
                            field = sumFieldLabel,
                            crop = cDisplay,
                            area = (propArea > 0.001) and RHM_UnitConverter.formatArea(propArea, sys) or "--",
                            harvested = string.format("%s (%.0f L)", RHM_UnitConverter.formatMass(cTons, sys), cVol),
                            yield = (cYield > 0.01) and RHM_UnitConverter.formatYield(cYield, sys) or "--",
                            loss = isLossEnabled and string.format("%.2f%%", lossPct) or "OFF",
                            lossPct = isLossEnabled and lossPct or nil,
                            lossMoney = money,
                            money = rowMoney
                        })
                    end
                end
            end

            if not hasCrops then
                local harvT = (summary.harvestedMassKg and summary.harvestedMassKg > 0) and (summary.harvestedMassKg * 0.001) or (totalL * 0.00075)
                table.insert(self.historyData, {
                    year = yTag,
                    field = sumFieldLabel,
                    crop = summary.topCropsText or "--",
                    area = RHM_UnitConverter.formatArea(summary.harvestedAreaHa, sys),
                    harvested = string.format("%s (%.0f L)", RHM_UnitConverter.formatMass(harvT, sys), totalL),
                    yield = (summary.avgYield and summary.avgYield > 0.01) and RHM_UnitConverter.formatYield(summary.avgYield, sys) or "--",
                    loss = isLossEnabled and string.format("%.2f%%", lossPct) or "OFF",
                    lossPct = isLossEnabled and lossPct or nil,
                    lossMoney = money,
                    money = rowMoney
                })
            end
        end
    end

    if #self.historyData == 0 then
        table.insert(self.historyData, {
            year = "--",
            field = "--",
            crop = g_i18n:getText("rhm_hist_empty") or "No Records For This Season",
            area = "--",
            harvested = "--",
            yield = "--",
            loss = "--",
            money = "--"
        })
    end

    if self.historyTable then
        self.historyTable:reloadData()
    end
end

-- ============================================================================
-- SmoothList DataSource / Delegate Callbacks
-- ============================================================================

function RHM_HarvestHistoryFleet:getNumberOfSections()
    return 1
end

function RHM_HarvestHistoryFleet:getNumberOfItemsInSection(list, section)
    if list == self.historyTable then
        return #self.historyData
    end
    return #self.fleetData
end

function RHM_HarvestHistoryFleet:getTitleForSectionHeader(list, section)
    return ""
end

function RHM_HarvestHistoryFleet:populateCellForItemInSection(list, section, index, cell)
    if list == self.historyTable then
        local entry = self.historyData[index]
        if not entry then return end

        local yElem = cell:getDescendantByName("histYear")
        if yElem and yElem.setText then yElem:setText(entry.year) end

        local fElem = cell:getDescendantByName("histField")
        if fElem and fElem.setText then fElem:setText(entry.field) end

        local cElem = cell:getDescendantByName("histCrop")
        if cElem and cElem.setText then cElem:setText(entry.crop) end

        local aElem = cell:getDescendantByName("histArea")
        if aElem and aElem.setText then aElem:setText(entry.area) end

        local hElem = cell:getDescendantByName("histHarvested")
        if hElem and hElem.setText then hElem:setText(entry.harvested) end

        local ydElem = cell:getDescendantByName("histYield")
        if ydElem and ydElem.setText then ydElem:setText(entry.yield) end

        local lElem = cell:getDescendantByName("histLoss")
        if lElem and lElem.setText then
            lElem:setText(entry.loss)
            if entry.lossPct ~= nil then
                RHM_UIColors.applyTextColor(lElem, RHM_UIColors.getLossColor(entry.lossPct))
            else
                RHM_UIColors.applyTextColor(lElem, RHM_UIColors.GRAY)
            end
        end

        local mElem = cell:getDescendantByName("histMoney")
        if mElem and mElem.setText then
            mElem:setText(entry.money)
            if entry.lossMoney and entry.lossMoney > 0 then
                RHM_UIColors.applyTextColor(mElem, RHM_UIColors.RED)
            else
                RHM_UIColors.applyTextColor(mElem, RHM_UIColors.WHITE)
            end
        end
        return
    end

    -- Fleet Table Population
    local entry = self.fleetData[index]
    if not entry then return end

    local nameElem = cell:getDescendantByName("machineName")
    if nameElem and nameElem.setText then
        local displayName = entry.name
        if entry.isMission then
            local badge = (g_i18n and g_i18n:hasText("rhm_fleet_badge_mission") and g_i18n:getText("rhm_fleet_badge_mission")) or "[Contract]"
            displayName = string.format("%s %s", entry.name, badge)
        elseif entry.isLeased then
            local badge = (g_i18n and g_i18n:hasText("rhm_fleet_badge_leased") and g_i18n:getText("rhm_fleet_badge_leased")) or "[Leased]"
            displayName = string.format("%s %s", entry.name, badge)
        end
        nameElem:setText(displayName)
    end

    local fieldElem = cell:getDescendantByName("fieldStr")
    if fieldElem and fieldElem.setText then fieldElem:setText(entry.field or "--") end

    local statElem = cell:getDescendantByName("statusStr")
    if statElem and statElem.setText then
        statElem:setText(entry.status or "--")
        RHM_UIColors.applyTextColor(statElem, RHM_UIColors.getStatusColor(entry.statusCode))
    end

    local sys = (RHM_UnitConverter and RHM_UnitConverter.getActiveSystem and RHM_UnitConverter.getActiveSystem()) or 1
    local isLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss)

    local speedElem = cell:getDescendantByName("speedStr")
    if speedElem and speedElem.setText then
        if entry.isSold then
            speedElem:setText("--")
        else
            speedElem:setText(RHM_UnitConverter.formatSpeed(entry.speed or 0, sys))
        end
    end

    local loadElem = cell:getDescendantByName("loadStr")
    if loadElem and loadElem.setText then
        if entry.isSold then
            loadElem:setText("--")
            RHM_UIColors.applyTextColor(loadElem, RHM_UIColors.GRAY)
        else
            loadElem:setText(string.format("%.0f%%", (entry.engineLoad or 0) * 100.0))
            RHM_UIColors.applyTextColor(loadElem, RHM_UIColors.getLoadColor(entry.engineLoad))
        end
    end

    local lossElem = cell:getDescendantByName("lossStr")
    if lossElem and lossElem.setText then
        if isLossEnabled then
            local lp = entry.cropLoss or 0
            lossElem:setText(string.format("%.2f%%", lp))
            RHM_UIColors.applyTextColor(lossElem, RHM_UIColors.getLossColor(lp))
        else
            lossElem:setText("OFF")
            RHM_UIColors.applyTextColor(lossElem, RHM_UIColors.GRAY)
        end
    end

    local tankElem = cell:getDescendantByName("tankStr")
    if tankElem and tankElem.setText then
        if not entry.isSold and entry.capacity and entry.capacity > 0 then
            local cropSuffix = (entry.fillLevel and entry.fillLevel > 0 and entry.crop and entry.crop ~= "--") and (" " .. entry.crop) or ""
            tankElem:setText(string.format("%.0f L (%.0f%%)%s", entry.fillLevel or 0, entry.tankPct or 0, cropSuffix))
        else
            tankElem:setText("--")
        end
    end
end

function RHM_HarvestHistoryFleet:onClickListItem(list, section, index)
    if list == self.fleetTable and index and index >= 1 and index <= #self.fleetData then
        self.selectedIndex = index
        self:updateSelectedCardData()
    end
end

function RHM_HarvestHistoryFleet:onListSelectionChanged(list, section, index)
    if list == self.fleetTable and index and index >= 1 and index <= #self.fleetData then
        self.selectedIndex = index
        self:updateSelectedCardData()
    end
end
