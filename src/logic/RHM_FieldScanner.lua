-- ============================================================================
-- RHM_FieldScanner.lua
-- Realistic Harvesting Mod - Ground-Truth Field Topology & Crop Scanner (FS25)
-- ============================================================================
-- EN: Connected-component BFS over FieldDensityMap.GROUND_TYPE > 0 using
--     strict 4-neighbor orthogonal steps and 1m intermediate barrier checks.
--     Prevents false merges across roads, ditches, tracks, grass strips, farm
--     ownership boundaries, active contract parcels, or stray 1-pass scratches.
--     Computes authentic plowed area (ha) and live per-crop standing area (ha)
--     both server-side (targeted active combine field) and client-side (RH Map).
-- UA: Хвильовий сканер реальної геометрії полів (BFS) по FieldDensityMap.GROUND_TYPE > 0
--     із суворо ортогональними 4-сусідніми кроками та проміжними перевірками через 1 м.
--     Виключає хибні злиття через дороги, межі, смуги трави, власність ферм,
--     контрактні ділянки та випадкові зачепи плугом. Рахує точну площу ріллі
--     та живий залишок кожної культури на сервері та для карти RH на клієнті.
-- ============================================================================

RHM_FieldScanner = {}
local RHM_FieldScanner_mt = Class(RHM_FieldScanner)

local SERVER_BFS_BUDGET_SEC = 0.0020
local SERVER_BFS_MAX_CELLS = 1100
local CLIENT_COARSE_BUDGET_SEC = 0.0030
local CLIENT_BFS_BUDGET_SEC = 0.0035
local CLIENT_BFS_MAX_CELLS = 1800
local CLIENT_BG_COARSE_BUDGET_SEC = 0.0012
local CLIENT_BG_BFS_BUDGET_SEC = 0.0012
local CLIENT_BG_BFS_MAX_CELLS = 450

local SERVER_RESCAN_TTL_MS = 120000
local STANDING_CROP_REFRESH_MS = 8000
local STANDING_REFRESH_BUDGET_SEC = 0.0012
local STANDING_REFRESH_MAX_CELLS = 900
local CLIENT_OVERVIEW_TTL_MS = 300000

local DX = { 1, -1, 0, 0 }
local DZ = { 0, 0, 1, -1 }

local function nowSec()
    if getTimeSec ~= nil then
        return getTimeSec()
    end
    return (g_time or 0) * 0.001
end

local function upperCropKey(name)
    if not name or name == "" or name == "--" or name == "UNKNOWN" then
        return nil
    end
    return string.upper(tostring(name))
end

---Sanitizes crop titles when a map/mod lacks localized fillType entries (e.g. "Missing 'fillType_buckwheat'...").
function RHM_FieldScanner.sanitizeCropTitle(title, rawName)
    if title ~= nil and title ~= "" and not string.find(title, "^Missing '") then
        return title
    end
    local src = rawName or title or ""
    local extracted = string.match(src, "fillType_([%w_]+)")
    if extracted and extracted ~= "" then
        src = extracted
    elseif string.find(src, "^Missing '") then
        src = "Unknown Crop"
    end
    src = string.gsub(tostring(src), "_", " ")
    src = string.gsub(src, "(%a)([%w']*)", function(first, rest)
        return string.upper(first) .. string.lower(rest)
    end)
    return (src ~= "" and src) or "--"
end

---Filters out negligible crop remnants ("1-bush" seeding/harvest leftovers) based on field size.
function RHM_FieldScanner.isSignificantCropPatch(cropAreaHa, fieldRealAreaHa, isLargestCrop)
    local area = cropAreaHa or 0
    if isLargestCrop and area >= 0.04 then
        return true
    end
    local minHa = math.max(0.15, (fieldRealAreaHa or 0) * 0.015)
    return area >= minHa
end

function RHM_FieldScanner.new()
    local self = setmetatable({}, RHM_FieldScanner_mt)

    self.isInitialized = false
    self.terrainNode = nil
    self.terrainSize = 2048
    self.halfSize = 1024
    self.step = 2.0
    self.gridDim = 1024
    self.cellAreaHa = 0.0004
    self.minBridgeCells = 3

    self.groundTypeMapId = nil
    self.groundTypeMask = nil

    self._fruitCache = {}

    -- Server-side targeted field components (per farmId)
    self.serverComponents = {}      -- [farmId][compId] = comp
    self.serverCellToComp = {}      -- [farmId][cellIdx] = compId
    self.serverCompByField = {}     -- [farmId][fieldId] = compId
    self.serverJobs = {}            -- [farmId] = active bfs job
    self.serverStandingJobs = {}    -- [farmId] = time-sliced standing crop refresh job
    self._lastServerUpdateTimeMs = -1
    self._nextServerCompId = 1

    -- Client-side overview scan state (local active farm)
    self.clientFarmId = 0
    self.clientScanVersion = 0
    self.clientPhase = "idle"       -- "idle" | "coarse" | "scan"
    self.isForeground = false
    self._bgRefreshPending = false
    self._bgRefreshImmediate = false
    self._bgRefreshIfContractChanged = false
    self._bgRefreshDelayMs = 0
    self._lastClientUpdateTimeMs = -1
    self._lastClientContractSig = ""
    self.clientFarmComponents = {}  -- array of comp
    self.clientCompById = {}        -- [compId] = comp
    self.clientCellToComp = {}      -- [cellIdx] = compId
    self.clientCompByFieldId = {}   -- [fieldId] = comp
    self.clientSummary = nil
    self._clientJob = nil
    self._nextClientCompId = 1
    self._nextCustomIndex = 1

    if g_messageCenter ~= nil then
        if MessageType ~= nil then
            if MessageType.DAY_CHANGED ~= nil then
                g_messageCenter:subscribe(MessageType.DAY_CHANGED, self.onWorldTimeChanged, self)
            end
            if MessageType.PERIOD_CHANGED ~= nil then
                g_messageCenter:subscribe(MessageType.PERIOD_CHANGED, self.onWorldTimeChanged, self)
            end
            if MessageType.FARMLAND_OWNER_CHANGED ~= nil then
                g_messageCenter:subscribe(MessageType.FARMLAND_OWNER_CHANGED, self.onFarmlandOwnerChanged, self)
            end
            if MessageType.PLAYER_FARM_CHANGED ~= nil then
                g_messageCenter:subscribe(MessageType.PLAYER_FARM_CHANGED, self.onPlayerFarmChanged, self)
            end
            if MessageType.MISSION_DELETED ~= nil then
                g_messageCenter:subscribe(MessageType.MISSION_DELETED, self.onContractChanged, self)
            end
        end
        if MissionStartedEvent ~= nil then
            g_messageCenter:subscribe(MissionStartedEvent, self.onContractChanged, self)
        end
        if MissionFinishedEvent ~= nil then
            g_messageCenter:subscribe(MissionFinishedEvent, self.onContractChanged, self)
        end
    end

    return self
end

function RHM_FieldScanner:setForeground(isFg)
    self.isForeground = (isFg == true)
end

local function resolveActiveClientFarmId()
    local farmId = nil
    if g_currentMission ~= nil and g_currentMission.getFarmId ~= nil then
        farmId = g_currentMission:getFarmId()
    end
    if farmId == nil and g_localPlayer ~= nil then
        if g_localPlayer.getFarmId ~= nil then
            farmId = g_localPlayer:getFarmId()
        elseif g_localPlayer.farmId ~= nil then
            farmId = g_localPlayer.farmId
        end
    end
    if farmId == nil and RHM_Api ~= nil and RHM_Api.getActiveFarmId ~= nil then
        farmId = RHM_Api.getActiveFarmId()
    end
    farmId = tonumber(farmId) or 1

    if farmId == 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        local isMp = (g_currentMission ~= nil and g_currentMission.missionDynamicInfo ~= nil and g_currentMission.missionDynamicInfo.isMultiplayer == true)
        return isMp and 0 or 1
    end
    return farmId
end

function RHM_FieldScanner:onWorldTimeChanged()
    for _, compMap in pairs(self.serverComponents) do
        for _, comp in pairs(compMap) do
            comp.lastScannedMs = 0
        end
    end
    self._clientLastCompletedMs = 0
    self._bgRefreshPending = true
    self._bgRefreshIfContractChanged = false
    self._bgRefreshDelayMs = 3000

    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    if tracker ~= nil and tracker.onWorldTimeChanged ~= nil then
        tracker:onWorldTimeChanged()
    end
end

function RHM_FieldScanner:onFarmlandOwnerChanged(farmlandId, farmId, loadFromSavegame)
    if loadFromSavegame then
        return
    end
    self._clientLastCompletedMs = 0
    self._bgRefreshPending = true
    self._bgRefreshIfContractChanged = false
    self._bgRefreshDelayMs = 2500
end

function RHM_FieldScanner:onPlayerFarmChanged()
    local activeFarm = resolveActiveClientFarmId()
    if activeFarm <= 0 then
        return
    end
    if activeFarm == self.clientFarmId and self.clientSummary ~= nil then
        return
    end
    self._clientLastCompletedMs = 0
    self._bgRefreshPending = true
    self._bgRefreshImmediate = true
    self._bgRefreshIfContractChanged = false
    self._bgRefreshDelayMs = 400
end

function RHM_FieldScanner:onContractChanged(mission)
    local activeFarmId = (self.clientFarmId ~= nil and self.clientFarmId > 0) and self.clientFarmId or resolveActiveClientFarmId()
    if activeFarmId <= 0 then
        return
    end
    if mission ~= nil then
        local mFarm = mission.farmId
        local mField = mission.field
        local mFieldId = mission.fieldId or (mField and ((mField.getId and mField:getId()) or mField.fieldId or mField.id))
        local matchesTracked = (mFieldId ~= nil and self.clientCompByFieldId ~= nil and self.clientCompByFieldId[mFieldId] ~= nil)
        if mFarm ~= nil and mFarm ~= 0 and mFarm ~= activeFarmId and not matchesTracked then
            return
        end
    end
    local wasPending = (self._bgRefreshPending == true)
    self._bgRefreshPending = true
    self._bgRefreshImmediate = true
    self._bgRefreshDelayMs = 400
    if not wasPending then
        self._bgRefreshIfContractChanged = true
    end
end

function RHM_FieldScanner:delete()
    if g_messageCenter ~= nil then
        g_messageCenter:unsubscribeAll(self)
    end
    self.serverComponents = {}
    self.serverCellToComp = {}
    self.serverCompByField = {}
    self.serverJobs = {}
    self.serverStandingJobs = {}
    self.clientFarmComponents = {}
    self.clientCompById = {}
    self.clientCellToComp = {}
    self.clientCompByFieldId = {}
    self.clientSummary = nil
    self._clientJob = nil
    self._fruitCache = {}
    self.groundTypeMapId = nil
    self.groundTypeMask = nil
    self.isInitialized = false
end

function RHM_FieldScanner:ensureInitialized()
    if self.isInitialized then
        return true
    end

    local terrainNode = g_terrainNode or (g_currentMission and g_currentMission.terrainRootNode)
    if terrainNode == nil then
        return false
    end

    local terrainSize = (getTerrainSize ~= nil and getTerrainSize(terrainNode))
        or (g_currentMission and g_currentMission.terrainSize)
        or 2048
    if type(terrainSize) ~= "number" or terrainSize <= 0 then
        terrainSize = 2048
    end

    self.terrainNode = terrainNode
    self.terrainSize = terrainSize
    self.halfSize = terrainSize * 0.5
    self.step = (terrainSize <= 2048) and 2.0 or 4.0
    self.gridDim = math.max(1, math.floor(terrainSize / self.step))
    self.cellAreaHa = (self.step * self.step) / 10000.0
    self.minBridgeCells = (self.step <= 2.0) and 3 or 2

    self.groundTypeMapId = nil
    self.groundTypeMask = nil
    local fgs = g_currentMission and g_currentMission.fieldGroundSystem
    if fgs ~= nil and fgs.getDensityMapData ~= nil and FieldDensityMap ~= nil and FieldDensityMap.GROUND_TYPE ~= nil and bit32 ~= nil then
        local mapId, firstCh, numCh = fgs:getDensityMapData(FieldDensityMap.GROUND_TYPE)
        if mapId ~= nil and mapId ~= 0 and firstCh ~= nil and numCh ~= nil and numCh > 0 then
            self.groundTypeMapId = mapId
            self.groundTypeMask = bit32.lshift(bit32.lshift(1, numCh) - 1, firstCh)
        end
    end

    self.isInitialized = true
    return true
end

function RHM_FieldScanner:worldToGrid(wx, wz)
    local gx = math.floor((wx + self.halfSize) / self.step)
    local gz = math.floor((wz + self.halfSize) / self.step)
    if gx < 0 then gx = 0 elseif gx >= self.gridDim then gx = self.gridDim - 1 end
    if gz < 0 then gz = 0 elseif gz >= self.gridDim then gz = self.gridDim - 1 end
    return gx, gz
end

function RHM_FieldScanner:gridToCellIndex(gx, gz)
    return gz * self.gridDim + gx + 1
end

function RHM_FieldScanner:gridToWorld(gx, gz)
    return -self.halfSize + (gx + 0.5) * self.step, -self.halfSize + (gz + 0.5) * self.step
end

function RHM_FieldScanner:isGroundArable(wx, wz)
    if self.groundTypeMapId ~= nil and self.groundTypeMask ~= nil and getDensityAtWorldPos ~= nil and bit32 ~= nil then
        return bit32.band(getDensityAtWorldPos(self.groundTypeMapId, wx, 0, wz), self.groundTypeMask) ~= 0
    end
    return FSDensityMapUtil ~= nil
        and FSDensityMapUtil.getIsFieldAtWorldPos ~= nil
        and FSDensityMapUtil.getIsFieldAtWorldPos(wx, wz) == true
end

---Strictly checks every 1m intermediate point along an orthogonal step so even narrow dirt roads block traversal.
function RHM_FieldScanner:canStepOrthogonal(wx1, wz1, wx2, wz2)
    if not self:isGroundArable(wx2, wz2) then
        return false
    end
    local subSteps = (self.step <= 2.0) and 2 or 4
    local inv = 1.0 / subSteps
    for k = 1, subSteps - 1 do
        local t = k * inv
        local mx = wx1 + (wx2 - wx1) * t
        local mz = wz1 + (wz2 - wz1) * t
        if not self:isGroundArable(mx, mz) then
            return false
        end
    end
    return true
end

function RHM_FieldScanner:getFarmlandIdAt(wx, wz)
    if g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil then
        return g_farmlandManager:getFarmlandIdAtWorldPosition(wx, wz) or 0
    end
    return 0
end

function RHM_FieldScanner:getFarmlandOwner(fmlId)
    if fmlId == nil or fmlId <= 0 or g_farmlandManager == nil then
        return 0
    end
    if g_farmlandManager.getFarmlandOwner ~= nil then
        return g_farmlandManager:getFarmlandOwner(fmlId) or 0
    end
    if g_farmlandManager.farmlands ~= nil and g_farmlandManager.farmlands[fmlId] ~= nil then
        return g_farmlandManager.farmlands[fmlId].ownerFarmId or 0
    end
    return 0
end

function RHM_FieldScanner.getOwnedFarmlandSet(farmId)
    local owned = {}
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return owned
    end
    if g_farmlandManager == nil then
        return owned
    end
    if g_farmlandManager.getOwnedFarmlandIdsByFarmId ~= nil then
        local ids = g_farmlandManager:getOwnedFarmlandIdsByFarmId(farmId)
        if ids ~= nil then
            for _, id in pairs(ids) do
                if type(id) == "number" and id > 0 then
                    owned[id] = true
                end
            end
        end
    end
    if g_farmlandManager.farmlands ~= nil then
        for fmlId, fml in pairs(g_farmlandManager.farmlands) do
            local owner = fml.ownerFarmId
            if (owner == nil or owner == 0) and g_farmlandManager.getFarmlandOwner ~= nil then
                owner = g_farmlandManager:getFarmlandOwner(fmlId)
            end
            if owner == farmId then
                owned[fmlId] = true
            end
        end
    end
    return owned
end

function RHM_FieldScanner.getActiveContractFarmlands(farmId)
    local contracts = {}
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return contracts
    end
    local mm = g_missionManager or (g_currentMission and g_currentMission.missionManager)
    if mm == nil then
        return contracts
    end
    local missions = nil
    if mm.getActiveMissions ~= nil then
        missions = mm:getActiveMissions()
    elseif mm.getMissions ~= nil then
        missions = mm:getMissions()
    elseif mm.missions ~= nil then
        missions = mm.missions
    end
    if missions == nil then
        return contracts
    end

    for _, mission in pairs(missions) do
        local status = mission.status
        local isRunning = (MissionStatus ~= nil and status == MissionStatus.RUNNING) or (status == 2)
        if isRunning and mission.farmId == farmId then
            local mField = mission.field
            local mFieldId = mission.fieldId or (mField and ((mField.getId and mField:getId()) or mField.fieldId or mField.id))
            if mFieldId ~= nil and mFieldId > 0 then
                local fObj = mField or (g_fieldManager and g_fieldManager.getFieldById and g_fieldManager:getFieldById(mFieldId))
                local fmlId = (RHM_HarvestTracker and RHM_HarvestTracker.resolveFarmlandId and RHM_HarvestTracker.resolveFarmlandId(fObj)) or 0
                if (fmlId == nil or fmlId <= 0) and fObj ~= nil then
                    fmlId = fObj.farmlandId or (fObj.farmland and (fObj.farmland.id or fObj.farmland.farmlandId)) or 0
                end
                if fmlId ~= nil and fmlId > 0 then
                    local owner = (g_farmlandManager and g_farmlandManager.getFarmlandOwner and g_farmlandManager:getFarmlandOwner(fmlId)) or 0
                    if owner ~= farmId then
                        contracts[fmlId] = mFieldId
                    end
                end
            end
        end
    end
    return contracts
end

function RHM_FieldScanner.getActiveContractSignature(farmId)
    local contractFmls = RHM_FieldScanner.getActiveContractFarmlands(farmId)
    local contractIds = {}
    for fmlId, _ in pairs(contractFmls) do
        table.insert(contractIds, fmlId)
    end
    table.sort(contractIds)
    return table.concat(contractIds, ","), contractFmls
end

function RHM_FieldScanner:getFruitDescriptor(fruitIdx)
    if fruitIdx == nil or fruitIdx <= 0 then
        return nil
    end
    local cached = self._fruitCache[fruitIdx]
    if cached ~= nil then
        return (cached ~= false) and cached or nil
    end
    if g_fruitTypeManager == nil or g_fruitTypeManager.getFruitTypeByIndex == nil then
        self._fruitCache[fruitIdx] = false
        return nil
    end
    local ftDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitIdx)
    if ftDesc == nil then
        self._fruitCache[fruitIdx] = false
        return nil
    end

    local fillTypeIdx = ftDesc.fillTypeIndex or (g_fruitTypeManager.getFillTypeIndexByFruitTypeIndex and g_fruitTypeManager:getFillTypeIndexByFruitTypeIndex(fruitIdx))
    local fillType = (fillTypeIdx ~= nil and g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeByIndex ~= nil) and g_fillTypeManager:getFillTypeByIndex(fillTypeIdx) or nil
    local rawName = (fillType and fillType.name) or ftDesc.name or "UNKNOWN"
    local cropKey = upperCropKey(rawName) or string.upper(tostring(rawName))
    local rawTitle = (fillType and fillType.title and fillType.title ~= "" and fillType.title)
        or (ftDesc.fillType and ftDesc.fillType.title)
        or rawName
    local title = RHM_FieldScanner.sanitizeCropTitle(rawTitle, rawName)

    local info = {
        fruitTypeIndex = fruitIdx,
        fillTypeIndex = fillTypeIdx or FillType.UNKNOWN,
        cropName = rawName,
        cropKey = cropKey,
        title = title,
        minHarv = ftDesc.minHarvestingGrowthState or 0,
        maxHarv = ftDesc.maxHarvestingGrowthState or (ftDesc.minHarvestingGrowthState or 0),
        minPrep = ftDesc.minPreparingGrowthState or 0,
        maxPrep = ftDesc.maxPreparingGrowthState or (ftDesc.minPreparingGrowthState or 0),
        minForage = ftDesc.minForageGrowthState or 0,
        maxForage = ftDesc.maxForageGrowthState or (ftDesc.minForageGrowthState or 0),
        cutState = ftDesc.cutState or 0,
        cutStates = ftDesc.cutStates,
        witheredState = ftDesc.witheredState
    }
    self._fruitCache[fruitIdx] = info
    return info
end

function RHM_FieldScanner:classifyFruitAt(wx, wz)
    if FSDensityMapUtil == nil or FSDensityMapUtil.getFruitTypeIndexAtWorldPos == nil then
        return nil, "bare", nil
    end
    local fruitIdx, growthState = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(wx, wz)
    if fruitIdx == nil or fruitIdx <= 0 or growthState == nil or growthState <= 0 then
        return nil, "bare", nil
    end
    local info = self:getFruitDescriptor(fruitIdx)
    if info == nil then
        return nil, "bare", nil
    end

    if (info.cutStates ~= nil and info.cutStates[growthState] == true) or (info.cutState > 0 and growthState == info.cutState) then
        return info.cropKey, "cut", info
    end
    if info.witheredState ~= nil and growthState == info.witheredState then
        return info.cropKey, "withered", info
    end
    if info.minHarv > 0 and growthState >= info.minHarv and growthState <= info.maxHarv then
        return info.cropKey, "harvestable", info
    end
    if info.minPrep > 0 and growthState >= info.minPrep and growthState <= info.maxPrep then
        return info.cropKey, "harvestable", info
    end
    if info.minHarv == 0 and info.minForage > 0 and growthState >= info.minForage and growthState <= info.maxForage then
        return info.cropKey, "harvestable", info
    end
    return info.cropKey, "growing", info
end

---Maps a farmlandId to all g_fieldManager fields that physically overlap cells in `visited`.
function RHM_FieldScanner:resolveComponentFields(comp, visited)
    local farmlandIds = comp.farmlandIds
    local fieldsById = {}
    local memberIds = {}

    -- Gather candidate fields belonging to each touched farmland
    local fmlToFields = {}
    local fieldList = nil
    if g_fieldManager ~= nil then
        if g_fieldManager.getFields ~= nil then
            fieldList = g_fieldManager:getFields()
        end
        if fieldList == nil or next(fieldList) == nil then
            fieldList = g_fieldManager.fields or g_fieldManager.fieldList or g_fieldManager.idToField
        end
    end

    if fieldList ~= nil then
        for _, field in pairs(fieldList) do
            local fid = (field.getId and field:getId()) or field.fieldId or field.id
            if fid ~= nil and fid > 0 then
                local fmlId = (RHM_HarvestTracker and RHM_HarvestTracker.resolveFarmlandId and RHM_HarvestTracker.resolveFarmlandId(field)) or 0
                if fmlId ~= nil and fmlId > 0 and farmlandIds[fmlId] then
                    fmlToFields[fmlId] = fmlToFields[fmlId] or {}
                    table.insert(fmlToFields[fmlId], { id = fid, field = field })
                end
            end
        end
    end

    -- Fallback direct lookup via farmland.field if fieldList didn't include it
    for fmlId, _ in pairs(farmlandIds) do
        if fmlId > 0 and fmlToFields[fmlId] == nil then
            local fl = g_farmlandManager and ((g_farmlandManager.getFarmlandById and g_farmlandManager:getFarmlandById(fmlId)) or (g_farmlandManager.farmlands and g_farmlandManager.farmlands[fmlId]))
            local fld = fl and ((fl.getField and fl:getField()) or fl.field)
            local fid = fld and ((fld.getId and fld:getId()) or fld.fieldId or fld.id or fld.fieldIndex)
            if (fid == nil or fid <= 0) and g_fieldManager ~= nil and g_fieldManager.farmlandIdFieldMapping ~= nil then
                local mf = g_fieldManager.farmlandIdFieldMapping[fmlId]
                fld = fld or mf
                fid = mf and ((mf.getId and mf:getId()) or mf.fieldId or mf.id or mf.fieldIndex)
            end
            if fid ~= nil and fid > 0 then
                fmlToFields[fmlId] = { { id = fid, field = fld } }
            end
        end
    end

    local function isFieldTouchingComponent(fldObj)
        local cx, cz = nil, nil
        if fldObj.fieldPositionX and fldObj.fieldPositionZ then
            cx, cz = fldObj.fieldPositionX, fldObj.fieldPositionZ
        elseif fldObj.posX and fldObj.posZ then
            cx, cz = fldObj.posX, fldObj.posZ
        elseif fldObj.rootNode and fldObj.rootNode ~= 0 and entityExists(fldObj.rootNode) then
            cx, _, cz = getWorldTranslation(fldObj.rootNode)
        elseif fldObj.mapMarker and fldObj.mapMarker ~= 0 and entityExists(fldObj.mapMarker) then
            cx, _, cz = getWorldTranslation(fldObj.mapMarker)
        elseif fldObj.node and fldObj.node ~= 0 and entityExists(fldObj.node) then
            cx, _, cz = getWorldTranslation(fldObj.node)
        end
        if cx == nil or cz == nil then
            return true
        end
        local gx, gz = self:worldToGrid(cx, cz)
        for dz = -2, 2 do
            local tz = gz + dz
            if tz >= 0 and tz < self.gridDim then
                for dx = -2, 2 do
                    local tx = gx + dx
                    if tx >= 0 and tx < self.gridDim then
                        if visited[tz * self.gridDim + tx + 1] ~= nil then
                            return true
                        end
                    end
                end
            end
        end
        return false
    end

    for fmlId, candList in pairs(fmlToFields) do
        if #candList == 1 then
            local fid = candList[1].id
            if not fieldsById[fid] then
                fieldsById[fid] = true
                table.insert(memberIds, fid)
            end
        else
            local matchedAny = false
            for _, entry in ipairs(candList) do
                if isFieldTouchingComponent(entry.field) then
                    matchedAny = true
                    if not fieldsById[entry.id] then
                        fieldsById[entry.id] = true
                        table.insert(memberIds, entry.id)
                    end
                end
            end
            if not matchedAny then
                for _, entry in ipairs(candList) do
                    if not fieldsById[entry.id] then
                        fieldsById[entry.id] = true
                        table.insert(memberIds, entry.id)
                    end
                end
            end
        end
    end

    -- Also handle contract field id directly if known
    if comp.isContract and comp.contractFieldId ~= nil and comp.contractFieldId > 0 and not fieldsById[comp.contractFieldId] then
        fieldsById[comp.contractFieldId] = true
        table.insert(memberIds, comp.contractFieldId)
    end

    table.sort(memberIds)
    comp.memberFieldIds = memberIds

    local baseXmlHa = 0.0
    if RHM_HarvestTracker and RHM_HarvestTracker.getSingleFieldNominalAreaHa then
        for _, mId in ipairs(memberIds) do
            baseXmlHa = baseXmlHa + (RHM_HarvestTracker.getSingleFieldNominalAreaHa(mId, nil, nil) or 0)
        end
    end
    comp.baseXmlAreaHa = baseXmlHa

    if #memberIds > 0 then
        comp.masterFieldId = memberIds[1]
        comp.isCustom = false
    else
        comp.masterFieldId = -comp.id
        comp.isCustom = true
    end
end

function RHM_FieldScanner:createComponentRecord(compId, farmId, isContract, contractFieldId)
    return {
        id = compId,
        farmId = farmId,
        isContract = isContract == true,
        contractFieldId = contractFieldId or 0,
        isCustom = false,
        customIndex = 0,
        masterFieldId = 0,
        memberFieldIds = {},
        farmlandIds = {},
        cellCount = 0,
        bareCells = 0,
        realAreaHa = 0.0,
        baseXmlAreaHa = 0.0,
        sumX = 0.0,
        sumZ = 0.0,
        centerX = 0.0,
        centerZ = 0.0,
        minGx = self.gridDim - 1,
        maxGx = 0,
        minGz = self.gridDim - 1,
        maxGz = 0,
        -- [cropKey] = { cropName, title, fillTypeIndex, fruitTypeIndex, totalCells, harvestableCells,
        --               growingCells, cutCells, witheredCells, totalAreaHa, harvestableAreaHa, stateKey }
        crops = {},
        standingCellsByCrop = {},   -- only populated on server jobs: [cropKey] = { cellIdx, ... }
        lastScannedMs = g_time or 0
    }
end

function RHM_FieldScanner:accumulateCellIntoComponent(comp, gx, gz, idx, wx, wz, fmlId, recordStandingCells)
    comp.cellCount = comp.cellCount + 1
    if fmlId > 0 then
        comp.farmlandIds[fmlId] = true
    end
    comp.sumX = comp.sumX + wx
    comp.sumZ = comp.sumZ + wz
    if gx < comp.minGx then comp.minGx = gx end
    if gx > comp.maxGx then comp.maxGx = gx end
    if gz < comp.minGz then comp.minGz = gz end
    if gz > comp.maxGz then comp.maxGz = gz end

    local cropKey, state, info = self:classifyFruitAt(wx, wz)
    if cropKey == nil or info == nil then
        comp.bareCells = comp.bareCells + 1
        return
    end

    local cEntry = comp.crops[cropKey]
    if cEntry == nil then
        cEntry = {
            cropName = info.cropName,
            cropKey = cropKey,
            title = info.title,
            fillTypeIndex = info.fillTypeIndex,
            fruitTypeIndex = info.fruitTypeIndex,
            totalCells = 0,
            harvestableCells = 0,
            growingCells = 0,
            cutCells = 0,
            witheredCells = 0,
            totalAreaHa = 0.0,
            harvestableAreaHa = 0.0,
            stateKey = "growing"
        }
        comp.crops[cropKey] = cEntry
    end

    cEntry.totalCells = cEntry.totalCells + 1
    if state == "harvestable" then
        cEntry.harvestableCells = cEntry.harvestableCells + 1
        if recordStandingCells then
            local scList = comp.standingCellsByCrop[cropKey]
            if scList == nil then
                scList = {}
                comp.standingCellsByCrop[cropKey] = scList
            end
            scList[#scList + 1] = idx
        end
    elseif state == "growing" then
        cEntry.growingCells = cEntry.growingCells + 1
    elseif state == "cut" then
        cEntry.cutCells = cEntry.cutCells + 1
    elseif state == "withered" then
        cEntry.witheredCells = cEntry.witheredCells + 1
    end
end

function RHM_FieldScanner:finalizeComponent(comp, visited)
    local areaPerCell = self.cellAreaHa
    comp.realAreaHa = comp.cellCount * areaPerCell
    if comp.cellCount > 0 then
        comp.centerX = comp.sumX / comp.cellCount
        comp.centerZ = comp.sumZ / comp.cellCount
    end
    comp.bareAreaHa = comp.bareCells * areaPerCell

    for _, cEntry in pairs(comp.crops) do
        cEntry.totalAreaHa = cEntry.totalCells * areaPerCell
        cEntry.harvestableAreaHa = cEntry.harvestableCells * areaPerCell
        cEntry.growingAreaHa = cEntry.growingCells * areaPerCell
        cEntry.cutAreaHa = cEntry.cutCells * areaPerCell
        cEntry.witheredAreaHa = cEntry.witheredCells * areaPerCell
        if cEntry.harvestableCells > 0 then
            cEntry.stateKey = "ready"
        elseif cEntry.growingCells > 0 then
            cEntry.stateKey = "growing"
        elseif cEntry.witheredCells > 0 then
            cEntry.stateKey = "withered"
        elseif cEntry.cutCells > 0 then
            cEntry.stateKey = "cut"
        else
            cEntry.stateKey = "bare"
        end
    end

    self:resolveComponentFields(comp, visited)
    comp.lastScannedMs = g_time or 0
    local env = g_currentMission and g_currentMission.environment
    comp.scannedYear = (env and env.currentYear) or 1
    comp.scannedDay = (env and env.currentDay) or 1
    comp.scannedPeriod = (env and env.currentPeriod) or 1
end

---Creates a single-component two-stage 4-connected BFS job starting at (startGx, startGz).
function RHM_FieldScanner:startComponentBfsJob(comp, farmId, startGx, startGz, startFmlId, visited, ownerTable, recordStandingCells)
    local startIdx = self:gridToCellIndex(startGx, startGz)
    visited[startIdx] = comp.id

    local job = {
        comp = comp,
        farmId = farmId,
        startFmlId = startFmlId,
        visited = visited,
        ownerTable = ownerTable,
        recordStandingCells = recordStandingCells == true,
        qGx = { startGx },
        qGz = { startGz },
        qFml = { startFmlId },
        qHead = 1,
        qTail = 1,
        allowedFmls = { [startFmlId] = true },
        pendingBridges = {}, -- [otherFmlId] = { cells = { idx... }, gxs = { ... }, gzs = { ... }, seen = {} }
        fmlCheckedOwners = ownerTable or {},
        done = false
    }
    return job
end

---Advances a BFS job up to maxCells or budgetSec. Returns true when the component is complete.
function RHM_FieldScanner:stepComponentBfsJob(job, maxCells, budgetSec)
    if job == nil or job.done then
        return true
    end

    local tStart = nowSec()
    local gridDim = self.gridDim
    local comp = job.comp
    local visited = job.visited
    local allowedFmls = job.allowedFmls
    local pendingBridges = job.pendingBridges
    local isContract = comp.isContract
    local farmId = job.farmId
    local qGx = job.qGx
    local qGz = job.qGz
    local qFml = job.qFml
    local processed = 0

    while job.qHead <= job.qTail do
        local head = job.qHead
        job.qHead = head + 1

        local gx = qGx[head]
        local gz = qGz[head]
        local curFml = qFml[head]
        local idx = gz * gridDim + gx + 1
        local wx, wz = self:gridToWorld(gx, gz)

        self:accumulateCellIntoComponent(comp, gx, gz, idx, wx, wz, curFml, job.recordStandingCells)
        processed = processed + 1

        -- Push 4 orthogonal neighbors
        for dir = 1, 4 do
            local nx = gx + DX[dir]
            local nz = gz + DZ[dir]
            if nx >= 0 and nx < gridDim and nz >= 0 and nz < gridDim then
                local nIdx = nz * gridDim + nx + 1
                if visited[nIdx] == nil then
                    local nwx, nwz = self:gridToWorld(nx, nz)
                    if self:canStepOrthogonal(wx, wz, nwx, nwz) then
                        local nFml = self:getFarmlandIdAt(nwx, nwz)
                        if isContract then
                            if nFml == job.startFmlId then
                                visited[nIdx] = comp.id
                                local tail = job.qTail + 1
                                job.qTail = tail
                                qGx[tail] = nx
                                qGz[tail] = nz
                                qFml[tail] = nFml
                            end
                        elseif nFml == curFml or allowedFmls[nFml] == true then
                            visited[nIdx] = comp.id
                            local tail = job.qTail + 1
                            job.qTail = tail
                            qGx[tail] = nx
                            job.qGz[tail] = nz
                            qFml[tail] = nFml
                        elseif nFml > 0 then
                            local ownerOk = job.fmlCheckedOwners[nFml]
                            if ownerOk == nil then
                                ownerOk = (self:getFarmlandOwner(nFml) == farmId)
                                job.fmlCheckedOwners[nFml] = ownerOk
                            end
                            if ownerOk == true then
                                local bridge = pendingBridges[nFml]
                                if bridge == nil then
                                    bridge = { cells = {}, gxs = {}, gzs = {}, seen = {} }
                                    pendingBridges[nFml] = bridge
                                end
                                if not bridge.seen[nIdx] then
                                    bridge.seen[nIdx] = true
                                    local count = #bridge.cells + 1
                                    bridge.cells[count] = nIdx
                                    bridge.gxs[count] = nx
                                    bridge.gzs[count] = nz
                                    if count >= self.minBridgeCells then
                                        -- Bridge width threshold met: promote entire parcel and flush buffered crossing cells
                                        allowedFmls[nFml] = true
                                        for k = 1, count do
                                            local bIdx = bridge.cells[k]
                                            if visited[bIdx] == nil then
                                                visited[bIdx] = comp.id
                                                local tail = job.qTail + 1
                                                job.qTail = tail
                                                qGx[tail] = bridge.gxs[k]
                                                qGz[tail] = bridge.gzs[k]
                                                qFml[tail] = nFml
                                            end
                                        end
                                        pendingBridges[nFml] = nil
                                    end
                                end
                            end
                        end
                    end
                end
            end
        end

        if processed >= maxCells or ((processed % 64) == 0 and (nowSec() - tStart) >= budgetSec) then
            break
        end
    end

    if job.qHead > job.qTail then
        job.done = true
        self:finalizeComponent(comp, visited)
        return true
    end
    return false
end

-- ============================================================================
-- SERVER TARGETED HARVEST SCANNER
-- ============================================================================

function RHM_FieldScanner:refreshComponentStandingCrop(comp, cropKey)
    if comp == nil or cropKey == nil then
        return
    end
    local scList = comp.standingCellsByCrop and comp.standingCellsByCrop[cropKey]
    local cEntry = comp.crops and comp.crops[cropKey]
    if scList == nil or cEntry == nil then
        return
    end

    local gridDim = self.gridDim
    local keepCount = 0
    for i = 1, #scList do
        local idx = scList[i]
        local z0 = math.floor((idx - 1) / gridDim)
        local x0 = (idx - 1) - z0 * gridDim
        local wx, wz = self:gridToWorld(x0, z0)
        local cKey, state = self:classifyFruitAt(wx, wz)
        if state == "harvestable" and cKey == cropKey then
            keepCount = keepCount + 1
            scList[keepCount] = idx
        end
    end
    for i = #scList, keepCount + 1, -1 do
        scList[i] = nil
    end

    cEntry.harvestableCells = keepCount
    cEntry.harvestableAreaHa = keepCount * self.cellAreaHa
    local inferredCut = math.max(cEntry.cutCells or 0, (cEntry.totalCells or 0) - keepCount - (cEntry.growingCells or 0) - (cEntry.witheredCells or 0))
    cEntry.cutCells = inferredCut
    cEntry.cutAreaHa = inferredCut * self.cellAreaHa
    if keepCount > 0 then
        cEntry.stateKey = "ready"
    elseif cEntry.totalCells > 0 then
        cEntry.stateKey = "cut"
    end
end

function RHM_FieldScanner:startStandingRefreshJob(farmId, comp, cropKey)
    if comp == nil or cropKey == nil or self.serverStandingJobs[farmId] ~= nil then
        return
    end
    local scList = comp.standingCellsByCrop and comp.standingCellsByCrop[cropKey]
    local cEntry = comp.crops and comp.crops[cropKey]
    if scList == nil or cEntry == nil then
        return
    end
    self.serverStandingJobs[farmId] = {
        comp = comp,
        cropKey = cropKey,
        scList = scList,
        cEntry = cEntry,
        scanIdx = 1,
        keepCount = 0,
        total = #scList
    }
end

function RHM_FieldScanner:stepStandingRefreshJob(farmId, job)
    if job == nil then
        return true
    end
    local tStart = nowSec()
    local gridDim = self.gridDim
    local scList = job.scList
    local cropKey = job.cropKey
    local total = job.total
    local keepCount = job.keepCount
    local processed = 0

    while job.scanIdx <= total do
        local idx = scList[job.scanIdx]
        job.scanIdx = job.scanIdx + 1
        local z0 = math.floor((idx - 1) / gridDim)
        local x0 = (idx - 1) - z0 * gridDim
        local wx, wz = self:gridToWorld(x0, z0)
        local cKey, state = self:classifyFruitAt(wx, wz)
        if state == "harvestable" and cKey == cropKey then
            keepCount = keepCount + 1
            scList[keepCount] = idx
        end
        processed = processed + 1
        if processed >= STANDING_REFRESH_MAX_CELLS or ((processed % 64) == 0 and (nowSec() - tStart) >= STANDING_REFRESH_BUDGET_SEC) then
            break
        end
    end
    job.keepCount = keepCount

    if job.scanIdx > total then
        for i = total, keepCount + 1, -1 do
            scList[i] = nil
        end
        local cEntry = job.cEntry
        cEntry.harvestableCells = keepCount
        cEntry.harvestableAreaHa = keepCount * self.cellAreaHa
        local inferredCut = math.max(cEntry.cutCells or 0, (cEntry.totalCells or 0) - keepCount - (cEntry.growingCells or 0) - (cEntry.witheredCells or 0))
        cEntry.cutCells = inferredCut
        cEntry.cutAreaHa = inferredCut * self.cellAreaHa
        if keepCount > 0 then
            cEntry.stateKey = "ready"
        elseif cEntry.totalCells > 0 then
            cEntry.stateKey = "cut"
        else
            cEntry.stateKey = "bare"
        end
        local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
        if tracker ~= nil and tracker.applyScannedFieldComponent ~= nil then
            tracker:applyScannedFieldComponent(farmId, job.comp)
        end
        self.serverStandingJobs[farmId] = nil
        return true
    end
    return false
end

function RHM_FieldScanner:registerFinishedServerComponent(farmId, comp, jobVisited)
    self.serverComponents[farmId] = self.serverComponents[farmId] or {}
    self.serverCellToComp[farmId] = self.serverCellToComp[farmId] or {}
    self.serverCompByField[farmId] = self.serverCompByField[farmId] or {}

    local compMap = self.serverComponents[farmId]
    local cellMap = self.serverCellToComp[farmId]
    local fieldMap = self.serverCompByField[farmId]

    -- Evict old component mappings for any overlapping fieldId
    for _, fid in ipairs(comp.memberFieldIds) do
        local oldId = fieldMap[fid]
        if oldId ~= nil and oldId ~= comp.id then
            compMap[oldId] = nil
        end
    end

    compMap[comp.id] = comp
    for cIdx, cid in pairs(jobVisited) do
        if cid == comp.id then
            cellMap[cIdx] = comp.id
        end
    end
    for _, fid in ipairs(comp.memberFieldIds) do
        fieldMap[fid] = comp.id
    end
    if comp.masterFieldId ~= nil and comp.masterFieldId ~= 0 then
        fieldMap[comp.masterFieldId] = comp.id
    end

    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    if tracker ~= nil and tracker.applyScannedFieldComponent ~= nil then
        tracker:applyScannedFieldComponent(farmId, comp)
    end
end

function RHM_FieldScanner:getServerComponentAt(farmId, wx, wz)
    if not self:ensureInitialized() or wx == nil or wz == nil then
        return nil
    end
    local cellMap = self.serverCellToComp[farmId]
    local compMap = self.serverComponents[farmId]
    if cellMap == nil or compMap == nil then
        return nil
    end
    local gx, gz = self:worldToGrid(wx, wz)
    local idx = self:gridToCellIndex(gx, gz)
    local compId = cellMap[idx]
    if compId ~= nil then
        return compMap[compId]
    end
    return nil
end

function RHM_FieldScanner:getServerComponentByFieldId(farmId, fieldId)
    if fieldId == nil or fieldId == 0 then
        return nil
    end
    local fieldMap = self.serverCompByField[farmId]
    local compMap = self.serverComponents[farmId]
    if fieldMap == nil or compMap == nil then
        return nil
    end
    local compId = fieldMap[fieldId]
    if compId ~= nil then
        return compMap[compId]
    end
    return nil
end

function RHM_FieldScanner:onCombineActiveAt(farmId, wx, wz, fillTypeIndex, isContract, combine)
    if g_currentMission == nil or not g_currentMission:getIsServer() then
        return nil
    end
    if not self:ensureInitialized() or wx == nil or wz == nil then
        return nil
    end
    if farmId == nil then
        farmId = 1
    end

    local gx, gz = self:worldToGrid(wx, wz)
    local idx = self:gridToCellIndex(gx, gz)
    local cellMap = self.serverCellToComp[farmId]
    local compMap = self.serverComponents[farmId]
    local existingId = cellMap and cellMap[idx]
    local comp = (existingId ~= nil and compMap ~= nil) and compMap[existingId] or nil

    local curTime = g_time or 0
    if comp ~= nil then
        local cropKey = nil
        if fillTypeIndex ~= nil and fillTypeIndex ~= FillType.UNKNOWN and g_fillTypeManager ~= nil then
            local ft = g_fillTypeManager:getFillTypeByIndex(fillTypeIndex)
            cropKey = ft and upperCropKey(ft.name)
        end
        if cropKey ~= nil and comp.crops[cropKey] ~= nil and comp.standingCellsByCrop[cropKey] ~= nil then
            local lastRefresh = comp._lastStandingRefreshMs or 0
            if (curTime - lastRefresh) >= STANDING_CROP_REFRESH_MS then
                comp._lastStandingRefreshMs = curTime
                self:startStandingRefreshJob(farmId, comp, cropKey)
            end
        end

        if (curTime - (comp.lastScannedMs or 0)) < SERVER_RESCAN_TTL_MS then
            return comp
        end
    end

    -- Start BFS job if no active job for this farm covers this seed
    if self.serverJobs[farmId] ~= nil then
        return comp
    end

    -- Locate nearest arable pixel (within +-1 cell if combine center slightly trails cutter)
    local seedGx, seedGz = gx, gz
    local swx, swz = self:gridToWorld(seedGx, seedGz)
    if not self:isGroundArable(swx, swz) then
        local found = false
        for dz = -1, 1 do
            for dx = -1, 1 do
                local tx, tz = gx + dx, gz + dz
                if tx >= 0 and tx < self.gridDim and tz >= 0 and tz < self.gridDim then
                    local twx, twz = self:gridToWorld(tx, tz)
                    if self:isGroundArable(twx, twz) then
                        seedGx, seedGz = tx, tz
                        swx, swz = twx, twz
                        found = true
                        break
                    end
                end
            end
            if found then break end
        end
        if not found then
            return comp
        end
    end

    local startFmlId = self:getFarmlandIdAt(swx, swz)
    if not isContract and startFmlId > 0 then
        local owner = self:getFarmlandOwner(startFmlId)
        if owner ~= farmId then
            isContract = true
        end
    end

    local compId = self._nextServerCompId
    self._nextServerCompId = compId + 1
    local newComp = self:createComponentRecord(compId, farmId, isContract, nil)
    local visited = {}
    local job = self:startComponentBfsJob(newComp, farmId, seedGx, seedGz, startFmlId, visited, nil, true)
    job.visitedRef = visited
    self.serverJobs[farmId] = job

    -- Immediately step one slice so fast single fields often finish synchronously on tick 1
    if self:stepComponentBfsJob(job, SERVER_BFS_MAX_CELLS, SERVER_BFS_BUDGET_SEC) then
        self.serverJobs[farmId] = nil
        self:registerFinishedServerComponent(farmId, job.comp, visited)
        return job.comp
    end
    return comp
end

-- ============================================================================
-- CLIENT FULL-FARM OVERVIEW SCANNER (For RH Map Layer 3 & Farm Fields Tab)
-- ============================================================================

function RHM_FieldScanner:isClientScanning()
    return self.clientPhase ~= "idle"
end

function RHM_FieldScanner:hasClientScan()
    return self.clientScanVersion > 0
end

function RHM_FieldScanner:getClientScanProgress()
    if self.clientPhase == "idle" then
        return (self.clientScanVersion > 0) and 1.0 or 0.0
    end
    local job = self._clientJob
    if job == nil then
        return 0.0
    end
    if self.clientPhase == "coarse" then
        local tot = math.max(1, job.coarseDim)
        return math.min(0.25, (job.coarseGz / tot) * 0.25)
    end
    local tot = math.max(1, (job.scanMaxGz - job.scanMinGz + 1))
    return 0.25 + math.min(0.75, ((job.scanGz - job.scanMinGz) / tot) * 0.75)
end

function RHM_FieldScanner:getClientComponentAtWorldPos(wx, wz)
    if not self:ensureInitialized() or wx == nil or wz == nil then
        return nil
    end
    if wx < -self.halfSize or wx > self.halfSize or wz < -self.halfSize or wz > self.halfSize then
        return nil
    end
    local gx, gz = self:worldToGrid(wx, wz)
    local idx = self:gridToCellIndex(gx, gz)
    local compId = self.clientCellToComp[idx]
    if compId ~= nil then
        return self.clientCompById[compId]
    end
    return nil
end

function RHM_FieldScanner:getClientComponentByFieldId(farmId, fieldId)
    if fieldId == nil or fieldId == 0 or farmId ~= self.clientFarmId then
        return nil
    end
    return self.clientCompByFieldId[fieldId]
end

function RHM_FieldScanner:ensureClientFarmOverview(farmId, forceRebuild)
    if g_currentMission == nil or not g_currentMission:getIsClient() then
        return
    end
    if not self:ensureInitialized() then
        return
    end
    if farmId == nil then
        farmId = 1
    end

    local contractSig, contractFmls = RHM_FieldScanner.getActiveContractSignature(farmId)
    local contractChanged = (contractSig ~= (self._lastClientContractSig or ""))

    if not forceRebuild and self.clientFarmId == farmId and self.clientPhase == "idle" and self.clientSummary ~= nil then
        local curTime = g_time or 0
        if (not contractChanged) and (curTime - (self._clientLastCompletedMs or 0)) < CLIENT_OVERVIEW_TTL_MS then
            return
        end
    end
    if self.clientPhase ~= "idle" and self.clientFarmId == farmId and not forceRebuild and not contractChanged then
        return
    end

    self.clientFarmId = farmId
    self._lastClientContractSig = contractSig
    local ownedFmls = RHM_FieldScanner.getOwnedFarmlandSet(farmId)

    local allowedSet = {}
    local anyAllowed = false
    for fmlId, _ in pairs(ownedFmls) do
        allowedSet[fmlId] = true
        anyAllowed = true
    end
    for fmlId, _ in pairs(contractFmls) do
        allowedSet[fmlId] = true
        anyAllowed = true
    end

    if not anyAllowed then
        self.clientFarmComponents = {}
        self.clientCompById = {}
        self.clientCellToComp = {}
        self.clientCompByFieldId = {}
        self.clientSummary = {
            totalFields = 0,
            singleCount = 0,
            mergedCount = 0,
            customCount = 0,
            contractCount = 0,
            totalRealAreaHa = 0.0,
            ownedRealAreaHa = 0.0,
            contractRealAreaHa = 0.0
        }
        self.clientPhase = "idle"
        self.clientScanVersion = self.clientScanVersion + 1
        self._clientLastCompletedMs = g_time or 0
        self:notifyClientScanCompleted()
        return
    end

    local coarseStep = (self.terrainSize <= 2048) and 16.0 or 32.0
    local coarseDim = math.max(1, math.floor(self.terrainSize / coarseStep))

    self._clientJob = {
        farmId = farmId,
        ownedFmls = ownedFmls,
        contractFmls = contractFmls,
        allowedSet = allowedSet,
        coarseStep = coarseStep,
        coarseDim = coarseDim,
        coarseGz = 0,
        bboxMinWx = self.halfSize,
        bboxMaxWx = -self.halfSize,
        bboxMinWz = self.halfSize,
        bboxMaxWz = -self.halfSize,
        foundBbox = false,
        scanMinGx = 0,
        scanMaxGx = self.gridDim - 1,
        scanMinGz = 0,
        scanMaxGz = self.gridDim - 1,
        scanGx = 0,
        scanGz = 0,
        visited = {},
        components = {},
        compById = {},
        activeBfs = nil,
        ownerTable = {}
    }
    for fmlId, _ in pairs(ownedFmls) do
        self._clientJob.ownerTable[fmlId] = true
    end
    self._nextClientCompId = 1
    self._nextCustomIndex = 1
    self._bgRefreshPending = false
    self._bgRefreshImmediate = false
    self._bgRefreshIfContractChanged = false
    self._bgRefreshDelayMs = 0
    self.clientPhase = "coarse"
end

function RHM_FieldScanner:stepClientCoarse(job, unbudgeted)
    local tStart = nowSec()
    local budgetSec = self.isForeground and CLIENT_COARSE_BUDGET_SEC or CLIENT_BG_COARSE_BUDGET_SEC
    local coarseStep = job.coarseStep
    local coarseDim = job.coarseDim
    local halfSize = self.halfSize
    local allowedSet = job.allowedSet

    while job.coarseGz < coarseDim do
        local wz = -halfSize + (job.coarseGz + 0.5) * coarseStep
        for cx = 0, coarseDim - 1 do
            local wx = -halfSize + (cx + 0.5) * coarseStep
            local fmlId = self:getFarmlandIdAt(wx, wz)
            if fmlId > 0 and allowedSet[fmlId] then
                job.foundBbox = true
                local x0 = wx - coarseStep
                local x1 = wx + coarseStep
                local z0 = wz - coarseStep
                local z1 = wz + coarseStep
                if x0 < job.bboxMinWx then job.bboxMinWx = x0 end
                if x1 > job.bboxMaxWx then job.bboxMaxWx = x1 end
                if z0 < job.bboxMinWz then job.bboxMinWz = z0 end
                if z1 > job.bboxMaxWz then job.bboxMaxWz = z1 end
            end
        end
        job.coarseGz = job.coarseGz + 1
        if (not unbudgeted) and (nowSec() - tStart) >= budgetSec then
            break
        end
    end

    if job.coarseGz >= coarseDim then
        if not job.foundBbox then
            job.scanMinGx, job.scanMaxGx = 0, -1
            job.scanMinGz, job.scanMaxGz = 0, -1
        else
            job.scanMinGx, job.scanMinGz = self:worldToGrid(job.bboxMinWx, job.bboxMinWz)
            job.scanMaxGx, job.scanMaxGz = self:worldToGrid(job.bboxMaxWx, job.bboxMaxWz)
            job.scanGx = job.scanMinGx
            job.scanGz = job.scanMinGz
        end
        self.clientPhase = "scan"
    end
end

function RHM_FieldScanner:finalizeClientOverview(job)
    local summary = {
        totalFields = 0,
        singleCount = 0,
        mergedCount = 0,
        customCount = 0,
        contractCount = 0,
        totalRealAreaHa = 0.0,
        ownedRealAreaHa = 0.0,
        contractRealAreaHa = 0.0
    }
    local compByField = {}
    local customSeq = 1
    local kept = {}

    -- Process largest components first so separate custom plots on the same farmland never steal a named fieldId
    table.sort(job.components, function(a, b)
        return (a.realAreaHa or 0) > (b.realAreaHa or 0)
    end)

    for _, comp in ipairs(job.components) do
        -- Ignore tiny < 0.02 ha (50 cells on 2m / 13 cells on 4m) decorative artifacts
        if comp.realAreaHa >= 0.02 then
            if (not comp.isCustom) and (not comp.isContract) and comp.memberFieldIds ~= nil and #comp.memberFieldIds > 0 then
                local claimedCount = 0
                local freeMembers = {}
                for _, fid in ipairs(comp.memberFieldIds) do
                    if compByField[fid] == nil then
                        table.insert(freeMembers, fid)
                    else
                        claimedCount = claimedCount + 1
                    end
                end
                if #freeMembers == 0 and claimedCount > 0 then
                    comp.memberFieldIds = {}
                    comp.isCustom = true
                    comp.masterFieldId = -comp.id
                elseif claimedCount > 0 then
                    comp.memberFieldIds = freeMembers
                    comp.masterFieldId = freeMembers[1]
                end
            end

            kept[#kept + 1] = comp
            summary.totalFields = summary.totalFields + 1
            summary.totalRealAreaHa = summary.totalRealAreaHa + comp.realAreaHa

            if comp.isContract then
                summary.contractCount = summary.contractCount + 1
                summary.contractRealAreaHa = summary.contractRealAreaHa + comp.realAreaHa
            else
                summary.ownedRealAreaHa = summary.ownedRealAreaHa + comp.realAreaHa
                if comp.isCustom then
                    comp.customIndex = customSeq
                    customSeq = customSeq + 1
                    summary.customCount = summary.customCount + 1
                elseif #comp.memberFieldIds > 1 then
                    summary.mergedCount = summary.mergedCount + 1
                else
                    summary.singleCount = summary.singleCount + 1
                end
            end

            for _, fid in ipairs(comp.memberFieldIds) do
                if compByField[fid] == nil then
                    compByField[fid] = comp
                end
            end
            if comp.masterFieldId ~= 0 and compByField[comp.masterFieldId] == nil then
                compByField[comp.masterFieldId] = comp
            end
        else
            job.compById[comp.id] = nil
        end
    end

    self.clientFarmComponents = kept
    self.clientCompById = job.compById
    self.clientCellToComp = job.visited
    self.clientCompByFieldId = compByField
    self.clientSummary = summary
    self.clientPhase = "idle"
    self._clientJob = nil
    self.clientScanVersion = self.clientScanVersion + 1
    self._clientLastCompletedMs = g_time or 0
    self:notifyClientScanCompleted()

    -- If another contract was accepted/finished while this scan was running, immediately queue a fresh scan.
    local postSig = RHM_FieldScanner.getActiveContractSignature(job.farmId)
    if postSig ~= (self._lastClientContractSig or "") then
        self._bgRefreshPending = true
        self._bgRefreshImmediate = true
        self._bgRefreshIfContractChanged = true
        self._bgRefreshDelayMs = 150
    end
end

function RHM_FieldScanner:stepClientScan(job, unbudgeted)
    local tStart = nowSec()
    local budgetSec = unbudgeted and 10.0 or (self.isForeground and CLIENT_BFS_BUDGET_SEC or CLIENT_BG_BFS_BUDGET_SEC)
    local maxCells = unbudgeted and 200000 or (self.isForeground and CLIENT_BFS_MAX_CELLS or CLIENT_BG_BFS_MAX_CELLS)
    local gridDim = self.gridDim

    while unbudgeted or (nowSec() - tStart) < budgetSec do
        if job.activeBfs ~= nil then
            local finished = self:stepComponentBfsJob(job.activeBfs, maxCells, budgetSec)
            if finished then
                job.components[#job.components + 1] = job.activeBfs.comp
                job.compById[job.activeBfs.comp.id] = job.activeBfs.comp
                job.activeBfs = nil
            else
                break
            end
        else
            -- Advance bounding box sweep to find next unvisited arable seed cell on owned/contract farmland
            local seeded = false
            while job.scanGz <= job.scanMaxGz do
                local gz = job.scanGz
                while job.scanGx <= job.scanMaxGx do
                    local gx = job.scanGx
                    job.scanGx = gx + 1
                    local idx = gz * gridDim + gx + 1
                    if job.visited[idx] == nil then
                        local wx, wz = self:gridToWorld(gx, gz)
                        if self:isGroundArable(wx, wz) then
                            local fmlId = self:getFarmlandIdAt(wx, wz)
                            if fmlId > 0 and job.allowedSet[fmlId] then
                                local isContract = (job.contractFmls[fmlId] ~= nil) and (not job.ownedFmls[fmlId])
                                local contractFid = job.contractFmls[fmlId]
                                local compId = self._nextClientCompId
                                self._nextClientCompId = compId + 1
                                local comp = self:createComponentRecord(compId, job.farmId, isContract, contractFid)
                                job.activeBfs = self:startComponentBfsJob(comp, job.farmId, gx, gz, fmlId, job.visited, job.ownerTable, false)
                                seeded = true
                                break
                            end
                        end
                    end
                end
                if seeded then
                    break
                end
                job.scanGx = job.scanMinGx
                job.scanGz = gz + 1
                if (not unbudgeted) and (nowSec() - tStart) >= budgetSec then
                    break
                end
            end

            if not seeded and job.scanGz > job.scanMaxGz then
                self:finalizeClientOverview(job)
                return
            end
        end
    end
end

function RHM_FieldScanner:runClientFarmOverviewSync(farmId)
    if g_currentMission == nil or not g_currentMission:getIsClient() then
        return false
    end
    if farmId == nil or farmId <= 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        return false
    end
    self:ensureClientFarmOverview(farmId, true)
    local guard = 0
    while (self.clientPhase == "coarse" or self.clientPhase == "scan") and self._clientJob ~= nil and guard < 2000 do
        guard = guard + 1
        if self.clientPhase == "coarse" then
            self:stepClientCoarse(self._clientJob, true)
        elseif self.clientPhase == "scan" then
            self:stepClientScan(self._clientJob, true)
        end
    end
    return (self.clientPhase == "idle" and self.clientSummary ~= nil)
end

function RHM_FieldScanner:notifyClientScanCompleted()
    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mapMgr ~= nil and mapMgr.onFieldScanCompleted ~= nil then
        mapMgr:onFieldScanCompleted(self)
    end
end

function RHM_FieldScanner:update(dt)
    if not self.isInitialized then
        return
    end

    local diag = RHM_DiagnosticTool
    local t0 = (diag and diag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil

    local nowMs = g_time or 0

    -- Step server per-farm active combine BFS and incremental standing-crop refresh jobs (deduplicated per frame)
    if g_currentMission ~= nil and g_currentMission:getIsServer() and self._lastServerUpdateTimeMs ~= nowMs then
        self._lastServerUpdateTimeMs = nowMs
        for farmId, job in pairs(self.serverJobs) do
            if self:stepComponentBfsJob(job, SERVER_BFS_MAX_CELLS, SERVER_BFS_BUDGET_SEC) then
                self.serverJobs[farmId] = nil
                self:registerFinishedServerComponent(farmId, job.comp, job.visitedRef)
            end
        end
        for farmId, sJob in pairs(self.serverStandingJobs) do
            self:stepStandingRefreshJob(farmId, sJob)
        end
    end

    -- Step client overview scan job (deduplicated per frame so manager + GUI never double-step)
    if self.clientPhase == "coarse" or self.clientPhase == "scan" then
        if self._lastClientUpdateTimeMs ~= nowMs then
            self._lastClientUpdateTimeMs = nowMs
            if self.clientPhase == "coarse" and self._clientJob ~= nil then
                self:stepClientCoarse(self._clientJob)
            elseif self.clientPhase == "scan" and self._clientJob ~= nil then
                self:stepClientScan(self._clientJob)
            end
        end
    end

    if t0 ~= nil then
        diag.perfSample("fieldScanner", (getTimeSec() - t0) * 1000.0)
    end
end
