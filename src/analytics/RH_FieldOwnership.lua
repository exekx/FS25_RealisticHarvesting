-- EN: Farm ownership, contract/NPC field detection (owner == 0), canonical farmland ID resolution,
--     nominal field area calculation, and non-crop/straw guards.
-- UA: Власність ферми, контрактні/NPC поля, канонічний farmlandId, номінальна площа та захист соломи.

RH_FieldOwnership = {}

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

RH_FieldOwnership.hasFarmManagementRights = hasFarmManagementRights

function RH_HarvestTracker:getOwnedFieldIds(farmId)
    local targetFarm = farmId
    if targetFarm == nil then
        targetFarm = (RH_Api and RH_Api.getActiveFarmId and RH_Api.getActiveFarmId()) or 1
    end
    if targetFarm <= 0 or (FarmManager ~= nil and targetFarm == FarmManager.SPECTATOR_FARM_ID) then
        return {}
    end
    local farm = self:getFarmData(targetFarm)
    local ownedIds = {}
    local ownedFarmlands = {}
    if g_farmlandManager then
        if g_farmlandManager.getOwnedFarmlandIdsByFarmId then
            local ids = g_farmlandManager:getOwnedFarmlandIdsByFarmId(targetFarm)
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
                if owner == targetFarm then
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
function RH_HarvestTracker.resolveFarmlandId(field)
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

---EN: Applies completed RH_FieldScanner component topology & crop areas to farm data.
---UA: Застосовує результати сканування реальної геометрії та площ культур до даних ферми.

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
function RH_HarvestTracker.isNonCropUtilityName(name)
    if type(name) ~= "string" or name == "" then
        return false
    end
    return NON_CROP_UTILITY_NAMES[string.upper(name)] == true
end

---@param liters number|nil
---@param massKg number|nil
---@param cropName string|nil
---@return number
function RH_HarvestTracker.sanitizeStrawMassKg(liters, massKg, cropName)
    local l = tonumber(liters) or 0
    local m = tonumber(massKg) or 0
    if l > 0 and (m <= 0 or (m / l) > 0.25) then
        local dKgPerL = (RH_UnitConverter and RH_UnitConverter.getCropDensityKgPerLiter
            and RH_UnitConverter.getCropDensityKgPerLiter(cropName or "STRAW")) or 0.06
        if dKgPerL > 0.25 then
            dKgPerL = 0.06
        end
        return l * dKgPerL
    end
    return m
end

---@param cropName string|nil
---@return boolean isStraw
function RH_HarvestTracker.isStrawCropName(cropName)
    if not cropName or cropName == "--" or cropName == "UNKNOWN" then
        return false
    end
    local u = string.upper(tostring(cropName))
    return u == "STRAW" or u == "STRAW_WINDROW" or (string.find(u, "STRAW", 1, true) ~= nil)
end


function RH_HarvestTracker.isFieldOwnedByFarm(fieldId, farmId)
    if not fieldId or fieldId == 0 then
        return nil
    end
    local farm = farmId
    if farm == nil then
        farm = (RH_Api and RH_Api.getActiveFarmId and RH_Api.getActiveFarmId()) or 1
    end
    if farm <= 0 or (FarmManager ~= nil and farm == FarmManager.SPECTATOR_FARM_ID) then
        return false
    end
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
function RH_HarvestTracker.isContractField(fieldId, farmId)
    if not fieldId or fieldId <= 0 then return false end
    local farm = farmId
    if farm == nil then
        farm = (RH_Api and RH_Api.getActiveFarmId and RH_Api.getActiveFarmId()) or 1
    end
    if farm <= 0 or (FarmManager ~= nil and farm == FarmManager.SPECTATOR_FARM_ID) then
        return false
    end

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
function RH_HarvestTracker.isGhostNonFieldId(fid, farmId)
    if fid == nil or fid == 0 then
        return true
    end
    -- Negative IDs represent authentic player-plowed custom fields detected by RH_FieldScanner
    if fid < 0 then
        return false
    end
    if g_fieldManager and g_fieldManager.getFieldById and g_fieldManager:getFieldById(fid) ~= nil then
        return false
    end
    local fId = farmId or 1
    if RH_HarvestTracker.isContractField(fid, fId) then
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
---    Prioritizes RH_FieldScanner ground-truth components, then falls back to g_fieldManager
---    only on arable buyable farmland (never fabricating fields from road/verge parcels).
---UA: Визначає об'єкт поля, ID поля та ID ділянки (farmland) для будь-якої світової координати.
---@param wx number World X coordinate
---@param wz number World Z coordinate
---@param vehicle table|nil Optional vehicle reference for helper/course/cutter inspection
---@return table|nil field Field object from g_fieldManager if located on a field, or nil
---@return number fieldId ID of the field (1..N, or < 0 for custom plowed field), or 0 if on non-field terrain / yard
---@return number farmlandId ID of the underlying farmland parcel (0 if outside map/road)
function RH_HarvestTracker.getFieldAtWorldPosition(wx, wz, vehicle)
    if not wx or not wz then return nil, 0, 0 end

    -- 0. Authoritative RH_FieldScanner ground-truth lookup (supports merged clusters, custom plowed fields, and contracts)
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner ~= nil then
        local farmId = (vehicle and vehicle.getOwnerFarmId and vehicle:getOwnerFarmId())
                    or (RH_Api and RH_Api.getActiveFarmId and RH_Api.getActiveFarmId())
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
        if RH_Combine and RH_Combine.getAllAttachedCutters then
            local cutters = RH_Combine.getAllAttachedCutters(vehicle, vehicle.spec_rh_Combine and vehicle.spec_rh_Combine._attachedCuttersBuffer)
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
                local cf, cfid, cfml = RH_HarvestTracker.getFieldAtWorldPosition(cx, cz, nil)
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
        if RH_Combine and RH_Combine.getAllAttachedCutters then
            cutters = RH_Combine.getAllAttachedCutters(vehicle, vehicle.spec_rh_Combine and vehicle.spec_rh_Combine._attachedCuttersBuffer)
        elseif vehicle.spec_combine and vehicle.spec_combine.attachedCutters then
            cutters = vehicle.spec_combine.attachedCutters
        end
        if cutters then
            for c, _ in pairs(cutters) do
                if c.rootNode then
                    local cx, _, cz = getWorldTranslation(c.rootNode)
                    if math.abs(cx - wx) > 0.5 or math.abs(cz - wz) > 0.5 then
                        local cf, cfid, cfml = RH_HarvestTracker.getFieldAtWorldPosition(cx, cz, nil)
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

function RH_HarvestTracker.getSingleFieldNominalAreaHa(fieldId, field, fmlId)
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
function RH_HarvestTracker.getFieldNominalAreaHa(fieldId, field, fmlId, farmId, cropName)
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
                totalClusterArea = totalClusterArea + RH_HarvestTracker.getSingleFieldNominalAreaHa(mId, nil, nil)
            end
            if totalClusterArea > 0 then
                return totalClusterArea
            end
        end
    end

    return RH_HarvestTracker.getSingleFieldNominalAreaHa(fieldId, field, fmlId)
end

---EN: Queries all farm fields (both owned land and active/completed contract fields) with production metrics.
---UA: Отримує повний список полів ферми (власні угіддя та контрактні роботи) з метриками врожайності.
---@param farmId number
---@return table fieldList
