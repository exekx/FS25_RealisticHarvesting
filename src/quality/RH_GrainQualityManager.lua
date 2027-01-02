-- ============================================================================
-- RH_GrainQualityManager.lua
-- Realistic Harvesting Mod - Transport, Storage & Elevator Grading Manager
-- ============================================================================
-- EN: Server-authoritative manager tracking volume-weighted crop quality and
--     moisture across vehicles (keyed by uniqueId#fillUnitIndex) and silos/
--     placeable storages (keyed by placeable uniqueId). Applies elevator
--     grading bonuses/deductions on SellingStation.sellFillType with 3-layer
--     contract protection and zero double-penalization alongside external
--     moisture providers.
-- UA: Серверний менеджер відстеження зваженої якості та вологості врожаю
--     в транспорті (uniqueId#fillUnitIndex) та сховищах/силосах (за uniqueId
--     споруди). Застосовує надбавки/утримання на елеваторі з 3-рівневим
--     захистом контрактів і без подвійних штрафів із зовнішніми провайдерами
--     вологості.
-- ============================================================================

RH_GrainQualityManager = {}
local GrainQualityManager_mt = Class(RH_GrainQualityManager)

local MOD_NAME = g_currentModName

RH_GrainQualityManager.STD_IMPURITY = 2.5
RH_GrainQualityManager.STD_CRACKED = 2.8
RH_GrainQualityManager.RECEIPT_DEBOUNCE_MS = 1200

RH_GrainQualityManager.MACHINE_TYPE_TO_CODE = {
    grain = 1,
    root = 2,
    specialty = 3,
}

RH_GrainQualityManager.CODE_TO_MACHINE_TYPE = {
    [1] = "grain",
    [2] = "root",
    [3] = "specialty",
}

local NON_QUALITY_FILLTYPES = {
    UNKNOWN = true, EMPTY = true, DIESEL = true, DEF = true, AIR = true,
    ELECTRICCHARGE = true, METHANE = true, WATER = true, MILK = true,
    SEEDS = true, LIME = true, FERTILIZER = true, LIQUIDFERTILIZER = true,
    HERBICIDE = true, MANURE = true, LIQUIDMANURE = true, DIGESTATE = true,
    SLURRY = true, SNOW = true, ROAD_SALT = true, SALT = true, STONE = true,
    WOODCHIPS = true, STRAW = true, STRAW_WINDROW = true, GRASS = true,
    GRASS_WINDROW = true, DRYGRASS = true, DRYGRASS_WINDROW = true, HAY = true,
    SILAGE = true, SILAGE_ADDITIVE = true, CHAFF = true, FORAGE = true,
    FORAGE_MIXING = true, TMR = true, MINERAL_FEED = true, PIGFOOD = true,
    COTTON = true, SUGARCANE = true, WOOL = true, EGG = true, HONEY = true,
    POPLAR = true, ALFALFA = true, ALFALFA_WINDROW = true, CLOVER = true,
    CLOVER_WINDROW = true,
}

local EXCLUDED_SUBSTRINGS = {
    "STRAW", "GRASS", "HAY", "SILAGE", "CHAFF", "WOODCHIP", "COTTON",
    "SUGARCANE", "FORAGE", "TMR", "MANURE", "SLURRY", "FERTILIZER",
    "HERBICIDE", "SEEDS", "LIME", "DIESEL", "WATER", "STONE", "SNOW",
    "WINDROW", "SWATH", "POPLAR",
}

RH_GrainQualityManager._mTypeCache = {}
RH_GrainQualityManager._hooksInstalled = false

-- ----------------------------------------------------------------------------
-- HELPERS
-- ----------------------------------------------------------------------------

local function getL10n(key, fallback)
    if g_i18n ~= nil and g_i18n.hasText ~= nil and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback or key
end

local function makeVehicleKey(uid, fuIdx)
    return uid .. "#" .. tostring(fuIdx or 1)
end

local function makeStorageKey(sKey, fillTypeIdx)
    return sKey .. "#" .. tostring(fillTypeIdx)
end
RH_GrainQualityManager.makeStorageKey = makeStorageKey

local function makeNetKey(netObjId, subIdx)
    return tostring(netObjId) .. "#" .. tostring(subIdx or 1)
end

local getNetObjId = RH_VehicleUtil.getNetObjId
local findVehicleByUniqueId = RH_VehicleUtil.findVehicleByUniqueId

function RH_GrainQualityManager.hasExternalMoistureProvider()
    if RH_MoistureAdapter ~= nil and RH_MoistureAdapter.hasExternalPricingProvider ~= nil then
        return RH_MoistureAdapter.hasExternalPricingProvider()
    end
    return false
end

local function formatMoneyValue(amount)
    local absAmt = math.abs(amount or 0)
    if g_i18n ~= nil and g_i18n.formatMoney ~= nil then
        return g_i18n:formatMoney(absAmt, 0, true, false)
    end
    return string.format("%.0f", absAmt)
end

---EN: Resolves the quality-tracking machineType ("grain", "root", "specialty") for a fillType index.
---    Returns nil for forage, cotton, sugarcane, straw, and all non-crop fillTypes.
---UA: Визначає тип системи якості ("grain", "root", "specialty") для fillType index.
---    Повертає nil для силосу, бавовни, цукрової тростини, соломи та не-зернових матеріалів.
function RH_GrainQualityManager.resolveQualityMachineType(fillTypeIdx)
    if fillTypeIdx == nil or fillTypeIdx <= 0 or (FillType ~= nil and fillTypeIdx == FillType.UNKNOWN) then
        return nil
    end

    local cached = RH_GrainQualityManager._mTypeCache[fillTypeIdx]
    if cached ~= nil then
        return (cached == false) and nil or cached
    end

    if g_fillTypeManager == nil or g_fillTypeManager.getFillTypeNameByIndex == nil then
        return nil
    end

    local rawName = g_fillTypeManager:getFillTypeNameByIndex(fillTypeIdx)
    if type(rawName) ~= "string" or rawName == "" then
        RH_GrainQualityManager._mTypeCache[fillTypeIdx] = false
        return nil
    end

    local upper = string.upper(rawName)
    if NON_QUALITY_FILLTYPES[upper] then
        RH_GrainQualityManager._mTypeCache[fillTypeIdx] = false
        return nil
    end

    for i = 1, #EXCLUDED_SUBSTRINGS do
        if upper:find(EXCLUDED_SUBSTRINGS[i], 1, true) ~= nil then
            RH_GrainQualityManager._mTypeCache[fillTypeIdx] = false
            return nil
        end
    end

    local resolved = nil
    if upper == "GRAPE" or upper == "OLIVE" then
        resolved = "specialty"
    else
        local lookupKey = upper
        if RH_CombineSettingsDatabase and RH_CombineSettingsDatabase.canonicalCropNames
            and RH_CombineSettingsDatabase.canonicalCropNames[upper] then
            lookupKey = RH_CombineSettingsDatabase.canonicalCropNames[upper]
        end
        local dbCrop = RH_CombineSettingsDatabase
            and RH_CombineSettingsDatabase.crops
            and (RH_CombineSettingsDatabase.crops[upper] or RH_CombineSettingsDatabase.crops[lookupKey])
        if dbCrop ~= nil and dbCrop.machineType ~= nil then
            local mt = dbCrop.machineType
            if mt == "grain" or mt == "root" or mt == "specialty" then
                resolved = mt
            end
        end

        if resolved == nil then
            -- Only classify unknown fillTypes that are genuine field-grown crops in FruitTypeManager.
            -- Processed/factory products (e.g., cleaned/dried grain, flour, cut sugarbeet, pellets, bulk minerals)
            -- have no fruitType and must be ignored by harvest quality tracking and elevator grading.
            if g_fruitTypeManager == nil or g_fruitTypeManager.getFruitTypeIndexByFillTypeIndex == nil then
                return nil
            end
            local isFieldFruit = g_fruitTypeManager:getFruitTypeIndexByFillTypeIndex(fillTypeIdx) ~= nil
            if isFieldFruit then
                local ms = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
                if ms ~= nil and ms.resolveMachineTypeForCrop ~= nil then
                    local mt = ms:resolveMachineTypeForCrop(upper, false)
                    if mt == "grain" or mt == "root" then
                        resolved = mt
                    end
                end
            end
        end
    end

    if resolved == "grain" or resolved == "root" or resolved == "specialty" then
        RH_GrainQualityManager._mTypeCache[fillTypeIdx] = resolved
        return resolved
    end

    RH_GrainQualityManager._mTypeCache[fillTypeIdx] = false
    return nil
end

function RH_GrainQualityManager.getQualityLabels(mType)
    if mType == "root" then
        return getL10n("rh_quality_dirt_short", "Dirt Tare"),
               getL10n("rh_quality_bruise_short", "Bruised")
    elseif mType == "specialty" or mType == "grape" or mType == "olive" then
        return getL10n("rh_quality_leaves_short", "Leaves"),
               getL10n("rh_quality_bruise_short", "Bruised")
    end
    return getL10n("rh_quality_impurity_short", "Trash"),
           getL10n("rh_quality_cracked_short", "Cracked")
end

-- ----------------------------------------------------------------------------
-- CONSTRUCTOR / LIFECYCLE
-- ----------------------------------------------------------------------------

function RH_GrainQualityManager.new()
    local self = setmetatable({}, GrainQualityManager_mt)

    self.vehicleBatches = {}
    self.storageBatches = {}
    self.clientVehicleBatchesByNetId = {}
    self.clientStorageBatchesByNetId = {}
    self.storageKeyCache = setmetatable({}, { __mode = "k" })
    self.storageByKey = setmetatable({}, { __mode = "v" })
    self._storageScanDone = false
    self._lastPlaceableCount = 0
    self.isMissionReady = false

    -- Pre-allocated synchronous discharge stack (zero allocations inside hot hooks)
    self._dischargeStack = {}
    for i = 1, 8 do
        self._dischargeStack[i] = {
            active = false,
            hasBatch = false,
            consumed = false,
            fillType = 0,
            moisture = 0.0,
            impurity = 0.0,
            cracked = 0.0,
            contractRatio = 0.0,
            machineType = "grain",
        }
    end
    self._dischargeStackTop = 0

    -- Pre-allocated synchronous silo loading accumulator
    self._loadAccum = {
        active = false,
        fillType = 0,
        totalLiters = 0.0,
        sumMoist = 0.0,
        sumMoistLiters = 0.0,
        sumImp = 0.0,
        sumCrk = 0.0,
        sumContract = 0.0,
        machineType = "grain",
        hasKnown = false,
    }

    -- Pre-allocated train sale batch map (reused across PlaceableTrainSystem:sellGoods)
    self._trainSaleActive = false
    self._trainSaleBatches = {}

    -- Debounced elevator sale accumulator (per farmId)
    self._pendingSales = {}
    self._hasPendingSales = false
    self._hasPendingStorageSync = false

    -- Register dedicated finance line items with safe fallback to HARVEST_INCOME
    self.moneyTypeBonus = MoneyType and MoneyType.HARVEST_INCOME or nil
    self.moneyTypePenalty = MoneyType and MoneyType.HARVEST_INCOME or nil
    if MoneyType ~= nil and MoneyType.register ~= nil and MOD_NAME ~= nil then
        local statName = (MoneyType.HARVEST_INCOME and MoneyType.HARVEST_INCOME.statistic) or "other"
        local bonus = MoneyType.register(statName, "rh_finance_quality_bonus", MOD_NAME)
        local penalty = MoneyType.register(statName, "rh_finance_quality_penalty", MOD_NAME)
        if bonus ~= nil then self.moneyTypeBonus = bonus end
        if penalty ~= nil then self.moneyTypePenalty = penalty end
    end

    self._subscribedMessages = false
    return self
end

function RH_GrainQualityManager:onMissionLoaded()
    RH_GrainQualityManager._mTypeCache = {}
    self._storageScanDone = false
    self:rebuildStorageKeyCache()
    self.isMissionReady = true

    if not self._subscribedMessages and g_messageCenter ~= nil then
        self._subscribedMessages = true
        if MessageType ~= nil and MessageType.PLACEABLE_ADDED ~= nil then
            g_messageCenter:subscribe(MessageType.PLACEABLE_ADDED, self.onPlaceableAdded, self)
        end
        if MessageType ~= nil and MessageType.PLACEABLE_REMOVED ~= nil then
            g_messageCenter:subscribe(MessageType.PLACEABLE_REMOVED, self.onPlaceableRemoved, self)
        end
        if MessageType ~= nil and MessageType.VEHICLE_REMOVED ~= nil then
            g_messageCenter:subscribe(MessageType.VEHICLE_REMOVED, self.onVehicleRemoved, self)
        end
    end
end

function RH_GrainQualityManager:onVehicleRemoved(vehicle)
    if vehicle == nil then
        return
    end
    local netId = getNetObjId(vehicle)
    if netId ~= nil and self.clientVehicleBatchesByNetId ~= nil then
        local nPrefix = tostring(netId) .. "#"
        local nLen = #nPrefix
        for k, _ in pairs(self.clientVehicleBatchesByNetId) do
            if string.sub(k, 1, nLen) == nPrefix then
                self.clientVehicleBatchesByNetId[k] = nil
            end
        end
    end
    if type(vehicle.uniqueId) ~= "string" or vehicle.uniqueId == "" then
        return
    end
    local prefix = vehicle.uniqueId .. "#"
    local pLen = #prefix
    local removedFu = nil
    for key, entry in pairs(self.vehicleBatches) do
        if string.sub(key, 1, pLen) == prefix then
            local fuIdx = (entry and entry.fuIdx) or tonumber(string.sub(key, pLen + 1)) or 1
            self.vehicleBatches[key] = nil
            if g_server ~= nil and RH_ContainerQualityEvent ~= nil and netId ~= nil and netId > 0 then
                removedFu = removedFu or {}
                table.insert(removedFu, {
                    netObjId = netId,
                    fuIdx = fuIdx,
                    fillType = 0,
                    moisture = 0,
                    impurity = 0,
                    cracked = 0,
                    mTypeCode = 1,
                })
            end
        end
    end
    if removedFu ~= nil and #removedFu > 0 then
        g_server:broadcastEvent(RH_ContainerQualityEvent.new(removedFu), false)
    end
end

function RH_GrainQualityManager:delete()
    if self._subscribedMessages and g_messageCenter ~= nil then
        g_messageCenter:unsubscribeAll(self)
        self._subscribedMessages = false
    end
    self.isMissionReady = false
    self.vehicleBatches = {}
    self.storageBatches = {}
    self.clientVehicleBatchesByNetId = {}
    self.clientStorageBatchesByNetId = {}
    self.storageKeyCache = setmetatable({}, { __mode = "k" })
    self.storageByKey = setmetatable({}, { __mode = "v" })
    self._pendingSales = {}
    self._hasPendingSales = false
    self._hasPendingStorageSync = false
    RH_GrainQualityManager._mTypeCache = {}
end

function RH_GrainQualityManager:getQualityMode()
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    if settings ~= nil and settings.grainQualityMode ~= nil then
        return settings.grainQualityMode
    end
    return 3
end

function RH_GrainQualityManager:onPlaceableAdded(placeable)
    self._storageScanDone = false
end

function RH_GrainQualityManager:onPlaceableRemoved(placeable)
    self._storageScanDone = false
    if placeable == nil then
        return
    end
    local uid = (placeable.getUniqueId ~= nil and placeable:getUniqueId()) or placeable.uniqueId
    if type(uid) ~= "string" or uid == "" then
        return
    end
    local prefix = uid .. ":"
    local pLen = #prefix
    for key, _ in pairs(self.storageBatches) do
        if string.sub(key, 1, pLen) == prefix then
            self.storageBatches[key] = nil
        end
    end
end

-- ----------------------------------------------------------------------------
-- DETERMINISTIC STORAGE KEY RESOLUTION
-- ----------------------------------------------------------------------------

function RH_GrainQualityManager:rebuildStorageKeyCache()
    local placeableSys = g_currentMission and g_currentMission.placeableSystem
    local placeables = placeableSys and placeableSys.placeables
    if placeables == nil then
        return
    end

    local cache = self.storageKeyCache
    local byKey = self.storageByKey
    for _, p in ipairs(placeables) do
        if p ~= nil then
            local uid = (p.getUniqueId ~= nil and p:getUniqueId()) or p.uniqueId
            if type(uid) == "string" and uid ~= "" then
                local siloSpec = p.spec_silo
                if siloSpec ~= nil and siloSpec.storages ~= nil then
                    for idx, st in ipairs(siloSpec.storages) do
                        if st ~= nil and cache[st] == nil then
                            local k = uid .. ":silo:" .. tostring(idx)
                            cache[st] = k
                            byKey[k] = st
                        end
                    end
                end

                local extSpec = p.spec_siloExtension
                if extSpec ~= nil and extSpec.storage ~= nil and cache[extSpec.storage] == nil then
                    local k = uid .. ":ext:1"
                    cache[extSpec.storage] = k
                    byKey[k] = extSpec.storage
                end

                local prodSpec = p.spec_productionPoint
                if prodSpec ~= nil and prodSpec.productionPoint ~= nil and prodSpec.productionPoint.storage ~= nil
                    and cache[prodSpec.productionPoint.storage] == nil then
                    local k = uid .. ":prod:1"
                    cache[prodSpec.productionPoint.storage] = k
                    byKey[k] = prodSpec.productionPoint.storage
                end

                local facSpec = p.spec_factory
                if facSpec ~= nil and facSpec.storage ~= nil and cache[facSpec.storage] == nil then
                    local k = uid .. ":fac:1"
                    cache[facSpec.storage] = k
                    byKey[k] = facSpec.storage
                end

                local conSpec = p.spec_constructible
                if conSpec ~= nil and conSpec.storage ~= nil and cache[conSpec.storage] == nil then
                    local k = uid .. ":con:1"
                    cache[conSpec.storage] = k
                    byKey[k] = conSpec.storage
                end
            end
        end
    end

    self._storageScanDone = true
    self._lastPlaceableCount = #placeables
end

function RH_GrainQualityManager:isPlaceableCacheStale()
    if not self._storageScanDone then
        return true
    end
    local placeableSys = g_currentMission and g_currentMission.placeableSystem
    local placeables = placeableSys and placeableSys.placeables
    return placeables ~= nil and #placeables ~= (self._lastPlaceableCount or 0)
end

function RH_GrainQualityManager:resolveStorageByKey(sKey)
    if type(sKey) ~= "string" or sKey == "" then
        return nil
    end
    local st = self.storageByKey[sKey]
    if st ~= nil then
        return st
    end
    if self:isPlaceableCacheStale() then
        self:rebuildStorageKeyCache()
        return self.storageByKey[sKey]
    end
    return nil
end

function RH_GrainQualityManager:resolveStorageKey(storage)
    if storage == nil then
        return nil
    end
    local key = self.storageKeyCache[storage]
    if key ~= nil then
        return key
    end
    if self:isPlaceableCacheStale() then
        self:rebuildStorageKeyCache()
        key = self.storageKeyCache[storage]
        if key ~= nil then
            return key
        end
    end
    return nil
end

-- ----------------------------------------------------------------------------
-- VEHICLE & STORAGE BATCH ACCESS / BLENDING / MP SYNC
-- ----------------------------------------------------------------------------

function RH_GrainQualityManager:getVehicleBatch(uniqueId, fillUnitIndex)
    if type(uniqueId) ~= "string" or uniqueId == "" then
        return nil
    end
    return self.vehicleBatches[makeVehicleKey(uniqueId, fillUnitIndex or 1)]
end

function RH_GrainQualityManager:getFirstVehicleBatch(uniqueId)
    if type(uniqueId) ~= "string" or uniqueId == "" then
        return nil
    end
    local prefix = uniqueId .. "#"
    local pLen = #prefix
    for k, entry in pairs(self.vehicleBatches) do
        if string.sub(k, 1, pLen) == prefix then
            return entry
        end
    end
    return nil
end

function RH_GrainQualityManager:applySyncedVehicleBatch(uid, fuIdx, fillType, moisture, impurity, cracked, mTypeCode)
    if type(uid) ~= "string" or uid == "" then
        return
    end
    local idx = math.max(1, math.floor(tonumber(fuIdx) or 1))
    local ft = math.floor(tonumber(fillType) or 0)
    local key = makeVehicleKey(uid, idx)
    if ft <= 0 then
        self.vehicleBatches[key] = nil
        return
    end
    local mType = RH_GrainQualityManager.CODE_TO_MACHINE_TYPE[mTypeCode or 1] or "grain"
    local entry = self.vehicleBatches[key]
    if entry == nil then
        entry = {
            uid = uid,
            fuIdx = idx,
            contractRatio = 0.0,
            lastSyncTime = 0,
            lastSyncImp = -1,
            lastSyncCrk = -1,
            lastSyncMoist = -1,
        }
        self.vehicleBatches[key] = entry
    end
    entry.fillType = ft
    entry.moisture = tonumber(moisture) or 0.0
    entry.impurity = tonumber(impurity) or 0.0
    entry.cracked = tonumber(cracked) or 0.0
    entry.machineType = mType
end

function RH_GrainQualityManager:getVehicleBatchForObject(vehicle, fillUnitIndex)
    if vehicle == nil then
        return nil
    end
    local idx = fillUnitIndex or 1
    local b = self:getVehicleBatch(vehicle.uniqueId, idx)
    if b ~= nil then
        return b
    end
    local netId = getNetObjId(vehicle)
    if netId ~= nil and self.clientVehicleBatchesByNetId ~= nil then
        return self.clientVehicleBatchesByNetId[makeNetKey(netId, idx)]
    end
    return nil
end

function RH_GrainQualityManager:getFirstVehicleBatchForObject(vehicle)
    if vehicle == nil then
        return nil
    end
    local b = self:getFirstVehicleBatch(vehicle.uniqueId)
    if b ~= nil then
        return b
    end
    local netId = getNetObjId(vehicle)
    if netId ~= nil and self.clientVehicleBatchesByNetId ~= nil then
        local prefix = tostring(netId) .. "#"
        local pLen = #prefix
        for k, entry in pairs(self.clientVehicleBatchesByNetId) do
            if string.sub(k, 1, pLen) == prefix then
                return entry
            end
        end
    end
    return nil
end

function RH_GrainQualityManager:getVehicleBatchByFillTypeForObject(vehicle, fillTypeIdx)
    if vehicle == nil or fillTypeIdx == nil or fillTypeIdx <= 0 then
        return nil
    end
    if type(vehicle.uniqueId) == "string" and vehicle.uniqueId ~= "" then
        local prefix = vehicle.uniqueId .. "#"
        local pLen = #prefix
        for k, entry in pairs(self.vehicleBatches) do
            if string.sub(k, 1, pLen) == prefix and entry ~= nil and entry.fillType == fillTypeIdx then
                return entry
            end
        end
    end
    local netId = getNetObjId(vehicle)
    if netId ~= nil and self.clientVehicleBatchesByNetId ~= nil then
        local prefix = tostring(netId) .. "#"
        local pLen = #prefix
        for k, entry in pairs(self.clientVehicleBatchesByNetId) do
            if string.sub(k, 1, pLen) == prefix and entry ~= nil and entry.fillType == fillTypeIdx then
                return entry
            end
        end
    end
    return nil
end

function RH_GrainQualityManager:applySyncedVehicleBatchByNetId(netObjId, fuIdx, fillType, moisture, impurity, cracked, mTypeCode)
    if netObjId == nil or netObjId <= 0 then
        return
    end
    local idx = math.max(1, math.floor(tonumber(fuIdx) or 1))
    local ft = math.floor(tonumber(fillType) or 0)
    self.clientVehicleBatchesByNetId = self.clientVehicleBatchesByNetId or {}
    local nKey = makeNetKey(netObjId, idx)
    if ft <= 0 then
        self.clientVehicleBatchesByNetId[nKey] = nil
    else
        local mType = RH_GrainQualityManager.CODE_TO_MACHINE_TYPE[mTypeCode or 1] or "grain"
        local entry = self.clientVehicleBatchesByNetId[nKey]
        if entry == nil then
            entry = {
                netObjId = netObjId,
                fuIdx = idx,
                contractRatio = 0.0,
                lastSyncTime = 0,
                lastSyncImp = -1,
                lastSyncCrk = -1,
                lastSyncMoist = -1,
            }
            self.clientVehicleBatchesByNetId[nKey] = entry
        end
        entry.fillType = ft
        entry.moisture = tonumber(moisture) or 0.0
        entry.impurity = tonumber(impurity) or 0.0
        entry.cracked = tonumber(cracked) or 0.0
        entry.machineType = mType
    end
    local veh = (NetworkUtil ~= nil and NetworkUtil.getObject ~= nil) and NetworkUtil.getObject(netObjId) or nil
    if veh ~= nil and type(veh.uniqueId) == "string" and veh.uniqueId ~= "" then
        self:applySyncedVehicleBatch(veh.uniqueId, idx, ft, moisture, impurity, cracked, mTypeCode)
    end
end

function RH_GrainQualityManager:broadcastVehicleBatchIfNeeded(entry, force, vehicleObj)
    if g_server == nil or RH_ContainerQualityEvent == nil or entry == nil then
        return
    end
    local now = (g_currentMission and g_currentMission.time) or g_time or 0
    local shouldSend = force == true
        or entry.lastSyncTime == 0
        or math.abs((entry.impurity or 0) - (entry.lastSyncImp or -1)) >= 0.15
        or math.abs((entry.cracked or 0) - (entry.lastSyncCrk or -1)) >= 0.15
        or math.abs((entry.moisture or 0) - (entry.lastSyncMoist or -1)) >= 0.30
        or (now - (entry.lastSyncTime or 0)) >= 1500
    if shouldSend then
        local veh = vehicleObj or findVehicleByUniqueId(entry.uid)
        local netId = getNetObjId(veh)
        if netId ~= nil and netId > 0 then
            local mCode = RH_GrainQualityManager.MACHINE_TYPE_TO_CODE[entry.machineType] or 1
            g_server:broadcastEvent(RH_ContainerQualityEvent.new(
                netId, entry.fuIdx, entry.fillType,
                entry.moisture, entry.impurity, entry.cracked, mCode
            ), false)
            entry.lastSyncTime = now
            entry.lastSyncImp = entry.impurity
            entry.lastSyncCrk = entry.cracked
            entry.lastSyncMoist = entry.moisture
        end
    end
end

function RH_GrainQualityManager:clearVehicleBatch(uniqueId, fillUnitIndex, shouldBroadcast, vehicleObj)
    local idx = math.max(1, math.floor(tonumber(fillUnitIndex) or 1))
    local veh = vehicleObj or findVehicleByUniqueId(uniqueId)
    local netId = getNetObjId(veh)
    if netId ~= nil and self.clientVehicleBatchesByNetId ~= nil then
        self.clientVehicleBatchesByNetId[makeNetKey(netId, idx)] = nil
    end
    if type(uniqueId) == "string" and uniqueId ~= "" then
        local key = makeVehicleKey(uniqueId, idx)
        if self.vehicleBatches[key] ~= nil then
            self.vehicleBatches[key] = nil
            if shouldBroadcast and g_server ~= nil and RH_ContainerQualityEvent ~= nil and netId ~= nil and netId > 0 then
                g_server:broadcastEvent(RH_ContainerQualityEvent.new(netId, idx, 0, 0, 0, 0, 1), false)
            end
        end
        local ms = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
        if ms ~= nil and ms.setContainerMoisture ~= nil then
            ms:setContainerMoisture(uniqueId, 0, 0, shouldBroadcast == true, veh)
        elseif ms ~= nil and ms.containerMoisture ~= nil then
            ms.containerMoisture[uniqueId] = nil
        end
    end
end

function RH_GrainQualityManager:blendIntoVehicle(targetObj, fuIdx, fillTypeIdx, prevFill, addedLiters, srcMoist, srcImp, srcCrk, srcContract, mType)
    if targetObj == nil or type(targetObj.uniqueId) ~= "string" or targetObj.uniqueId == "" then
        return nil
    end
    if addedLiters == nil or addedLiters <= 0.01 then
        return nil
    end

    local idx = math.max(1, math.floor(tonumber(fuIdx) or 1))
    local key = makeVehicleKey(targetObj.uniqueId, idx)
    local entry = self.vehicleBatches[key]
    local safePrev = math.max(0.0, prevFill or 0.0)

    if entry ~= nil and entry.fillType == fillTypeIdx and safePrev > 1.0 then
        local total = safePrev + addedLiters
        local oldM = entry.moisture or 0.0
        local inM = srcMoist or 0.0
        if oldM > 0.1 and inM > 0.1 then
            entry.moisture = ((safePrev * oldM) + (addedLiters * inM)) / total
        elseif inM > 0.1 then
            entry.moisture = inM
        end
        entry.impurity = ((safePrev * (entry.impurity or 0.0)) + (addedLiters * (srcImp or 0.0))) / total
        entry.cracked = ((safePrev * (entry.cracked or 0.0)) + (addedLiters * (srcCrk or 0.0))) / total
        entry.contractRatio = ((safePrev * (entry.contractRatio or 0.0)) + (addedLiters * (srcContract or 0.0))) / total
        entry.machineType = mType or entry.machineType or "grain"
    else
        if entry == nil then
            entry = {
                uid = targetObj.uniqueId,
                fuIdx = idx,
                lastSyncTime = 0,
                lastSyncImp = -1,
                lastSyncCrk = -1,
                lastSyncMoist = -1,
            }
            self.vehicleBatches[key] = entry
        end
        entry.fillType = fillTypeIdx
        entry.moisture = srcMoist or 0.0
        entry.impurity = srcImp or 0.0
        entry.cracked = srcCrk or 0.0
        entry.contractRatio = srcContract or 0.0
        entry.machineType = mType or "grain"
    end

    self:broadcastVehicleBatchIfNeeded(entry, false, targetObj)
    return entry
end

function RH_GrainQualityManager:blendIntoStorage(sKey, fillTypeIdx, prevFill, addedLiters, srcMoist, srcImp, srcCrk, srcContract, mType, storageObj)
    local key = makeStorageKey(sKey, fillTypeIdx)
    local entry = self.storageBatches[key]
    local safePrev = math.max(0.0, prevFill or 0.0)

    if entry ~= nil and safePrev > 1.0 then
        local total = safePrev + addedLiters
        local oldM = entry.moisture or 0.0
        local inM = srcMoist or 0.0
        if oldM > 0.1 and inM > 0.1 then
            entry.moisture = ((safePrev * oldM) + (addedLiters * inM)) / total
        elseif inM > 0.1 then
            entry.moisture = inM
        end
        entry.impurity = ((safePrev * (entry.impurity or 0.0)) + (addedLiters * (srcImp or 0.0))) / total
        entry.cracked = ((safePrev * (entry.cracked or 0.0)) + (addedLiters * (srcCrk or 0.0))) / total
        entry.contractRatio = ((safePrev * (entry.contractRatio or 0.0)) + (addedLiters * (srcContract or 0.0))) / total
        entry.machineType = mType or entry.machineType or "grain"
    else
        entry = {
            storageKey = sKey,
            fillType = fillTypeIdx,
            moisture = srcMoist or 0.0,
            impurity = srcImp or 0.0,
            cracked = srcCrk or 0.0,
            contractRatio = srcContract or 0.0,
            machineType = mType or "grain",
            lastSyncTime = 0,
            lastSyncImp = -1,
            lastSyncCrk = -1,
            lastSyncMoist = -1,
        }
        self.storageBatches[key] = entry
    end
    self:broadcastStorageBatchIfNeeded(entry, false, storageObj)
end

function RH_GrainQualityManager:getStorageBatch(sKey, fillTypeIdx)
    if type(sKey) ~= "string" or sKey == "" or fillTypeIdx == nil or fillTypeIdx <= 0 then
        return nil
    end
    return self.storageBatches[makeStorageKey(sKey, fillTypeIdx)]
end

function RH_GrainQualityManager:getStorageBatchForObject(storage, fillTypeIdx)
    if storage == nil or fillTypeIdx == nil or fillTypeIdx <= 0 then
        return nil
    end
    local sKey = self:resolveStorageKey(storage)
    if sKey ~= nil then
        local b = self:getStorageBatch(sKey, fillTypeIdx)
        if b ~= nil then
            return b
        end
    end
    local netId = getNetObjId(storage)
    if netId ~= nil and self.clientStorageBatchesByNetId ~= nil then
        return self.clientStorageBatchesByNetId[makeNetKey(netId, fillTypeIdx)]
    end
    return nil
end

function RH_GrainQualityManager:applySyncedStorageBatch(sKey, fillType, moisture, impurity, cracked, mTypeCode)
    if type(sKey) ~= "string" or sKey == "" then
        return
    end
    local ft = math.floor(tonumber(fillType) or 0)
    if ft <= 0 then
        return
    end
    local key = makeStorageKey(sKey, ft)
    if moisture == nil then
        self.storageBatches[key] = nil
        return
    end
    local mType = RH_GrainQualityManager.CODE_TO_MACHINE_TYPE[mTypeCode or 1] or "grain"
    local entry = self.storageBatches[key]
    if entry == nil then
        entry = {
            storageKey = sKey,
            fillType = ft,
            contractRatio = 0.0,
            lastSyncTime = 0,
            lastSyncImp = -1,
            lastSyncCrk = -1,
            lastSyncMoist = -1,
        }
        self.storageBatches[key] = entry
    end
    entry.moisture = tonumber(moisture) or 0.0
    entry.impurity = tonumber(impurity) or 0.0
    entry.cracked = tonumber(cracked) or 0.0
    entry.machineType = mType
end

function RH_GrainQualityManager:applySyncedStorageClear(sKey)
    if type(sKey) ~= "string" or sKey == "" then
        return
    end
    local prefix = sKey .. "#"
    local pLen = #prefix
    for key, _ in pairs(self.storageBatches) do
        if string.sub(key, 1, pLen) == prefix then
            self.storageBatches[key] = nil
        end
    end
end

function RH_GrainQualityManager:applySyncedStorageBatchByNetId(netObjId, fillType, moisture, impurity, cracked, mTypeCode)
    if netObjId == nil or netObjId <= 0 then
        return
    end
    local ft = math.floor(tonumber(fillType) or 0)
    if ft <= 0 then
        return
    end
    self.clientStorageBatchesByNetId = self.clientStorageBatchesByNetId or {}
    local nKey = makeNetKey(netObjId, ft)
    if moisture == nil then
        self.clientStorageBatchesByNetId[nKey] = nil
    else
        local mType = RH_GrainQualityManager.CODE_TO_MACHINE_TYPE[mTypeCode or 1] or "grain"
        local entry = self.clientStorageBatchesByNetId[nKey]
        if entry == nil then
            entry = {
                netObjId = netObjId,
                fillType = ft,
                contractRatio = 0.0,
                lastSyncTime = 0,
                lastSyncImp = -1,
                lastSyncCrk = -1,
                lastSyncMoist = -1,
            }
            self.clientStorageBatchesByNetId[nKey] = entry
        end
        entry.moisture = tonumber(moisture) or 0.0
        entry.impurity = tonumber(impurity) or 0.0
        entry.cracked = tonumber(cracked) or 0.0
        entry.machineType = mType
    end
    local st = (NetworkUtil ~= nil and NetworkUtil.getObject ~= nil) and NetworkUtil.getObject(netObjId) or nil
    if st ~= nil then
        local sKey = self:resolveStorageKey(st)
        if sKey ~= nil then
            self:applySyncedStorageBatch(sKey, ft, moisture, impurity, cracked, mTypeCode)
        end
    end
end

function RH_GrainQualityManager:applySyncedStorageClearByNetId(netObjId)
    if netObjId == nil or netObjId <= 0 then
        return
    end
    if self.clientStorageBatchesByNetId ~= nil then
        local prefix = tostring(netObjId) .. "#"
        local pLen = #prefix
        for key, _ in pairs(self.clientStorageBatchesByNetId) do
            if string.sub(key, 1, pLen) == prefix then
                self.clientStorageBatchesByNetId[key] = nil
            end
        end
    end
    local st = (NetworkUtil ~= nil and NetworkUtil.getObject ~= nil) and NetworkUtil.getObject(netObjId) or nil
    if st ~= nil then
        local sKey = self:resolveStorageKey(st)
        if sKey ~= nil then
            self:applySyncedStorageClear(sKey)
        end
    end
end

function RH_GrainQualityManager:broadcastStorageBatchIfNeeded(entry, force, storageObj)
    if g_server == nil or RH_ContainerQualityEvent == nil or entry == nil then
        return
    end
    local now = (g_currentMission and g_currentMission.time) or g_time or 0
    local shouldSend = force == true
        or (entry.lastSyncTime or 0) == 0
        or math.abs((entry.impurity or 0) - (entry.lastSyncImp or -1)) >= 0.15
        or math.abs((entry.cracked or 0) - (entry.lastSyncCrk or -1)) >= 0.15
        or math.abs((entry.moisture or 0) - (entry.lastSyncMoist or -1)) >= 0.30
        or (now - (entry.lastSyncTime or 0)) >= 1500
    if shouldSend then
        local st = storageObj or self:resolveStorageByKey(entry.storageKey)
        local netId = getNetObjId(st)
        if netId ~= nil and netId > 0 then
            local mCode = RH_GrainQualityManager.MACHINE_TYPE_TO_CODE[entry.machineType] or 1
            g_server:broadcastEvent(RH_ContainerQualityEvent.new(
                netId, 0, entry.fillType,
                entry.moisture, entry.impurity, entry.cracked, mCode
            ), false)
            entry.lastSyncTime = now
            entry.lastSyncImp = entry.impurity
            entry.lastSyncCrk = entry.cracked
            entry.lastSyncMoist = entry.moisture
            entry._syncPending = false
        end
    else
        entry._syncPending = true
        self._hasPendingStorageSync = true
    end
end

function RH_GrainQualityManager:clearStorageEntries(sKey, storageObj)
    local st = storageObj or self:resolveStorageByKey(sKey)
    local netId = getNetObjId(st)
    if netId ~= nil and self.clientStorageBatchesByNetId ~= nil then
        local nPrefix = tostring(netId) .. "#"
        local nLen = #nPrefix
        for key, _ in pairs(self.clientStorageBatchesByNetId) do
            if string.sub(key, 1, nLen) == nPrefix then
                self.clientStorageBatchesByNetId[key] = nil
            end
        end
    end
    if type(sKey) ~= "string" or sKey == "" then
        return
    end
    local prefix = sKey .. "#"
    local pLen = #prefix
    local clearedAny = false
    for key, _ in pairs(self.storageBatches) do
        if string.sub(key, 1, pLen) == prefix then
            self.storageBatches[key] = nil
            clearedAny = true
        end
    end
    if clearedAny and g_server ~= nil and RH_ContainerQualityEvent ~= nil and netId ~= nil and netId > 0 then
        g_server:broadcastEvent(RH_ContainerQualityEvent.new(netId, 0, 0, 0, 0, 0, 1), false)
    end
end

local function isFiniteNumber(v)
    return type(v) == "number" and v == v and v ~= math.huge and v ~= -math.huge
end

function RH_GrainQualityManager.resolveFillTypeIndex(fillType)
    if isFiniteNumber(fillType) then
        local ft = math.floor(fillType)
        if ft > 0 and (FillType == nil or ft ~= FillType.UNKNOWN) then
            return ft
        end
        return nil
    elseif type(fillType) == "string" and fillType ~= "" and g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeIndexByName ~= nil then
        local ft = g_fillTypeManager:getFillTypeIndexByName(string.upper(fillType))
        if ft ~= nil and ft > 0 and (FillType == nil or ft ~= FillType.UNKNOWN) then
            return ft
        end
    end
    return nil
end

local function getStorageOwnerFarmId(st)
    if st == nil then
        return nil
    end
    if st.getOwnerFarmId ~= nil then
        return st:getOwnerFarmId()
    end
    return st.ownerFarmId
end

function RH_GrainQualityManager:collectTargetStorages(storageOrPlaceable, farmId)
    local out = {}
    if type(storageOrPlaceable) ~= "table" then
        return out
    end
    if storageOrPlaceable.getFillLevel ~= nil and storageOrPlaceable.setFillLevel ~= nil then
        out[1] = storageOrPlaceable
        return out
    end
    local filterFarm = (type(farmId) == "number") and farmId or nil
    local seen = {}
    local function add(st)
        if st ~= nil and seen[st] == nil then
            seen[st] = true
            out[#out + 1] = st
        end
    end
    local siloSpec = storageOrPlaceable.spec_silo
    if siloSpec ~= nil and siloSpec.storages ~= nil then
        for _, st in ipairs(siloSpec.storages) do
            if st ~= nil then
                local stFarm = getStorageOwnerFarmId(st)
                if filterFarm == nil or stFarm == nil or stFarm == filterFarm then
                    add(st)
                end
            end
        end
    end
    local extSpec = storageOrPlaceable.spec_siloExtension
    if extSpec ~= nil then
        add(extSpec.storage)
    end
    local prodSpec = storageOrPlaceable.spec_productionPoint
    if prodSpec ~= nil and prodSpec.productionPoint ~= nil then
        add(prodSpec.productionPoint.storage)
    end
    local facSpec = storageOrPlaceable.spec_factory
    if facSpec ~= nil then
        add(facSpec.storage)
    end
    local conSpec = storageOrPlaceable.spec_constructible
    if conSpec ~= nil then
        add(conSpec.storage)
    end
    return out
end

function RH_GrainQualityManager:setStorageBatchValues(storageOrPlaceable, fillType, values, farmId)
    if g_server == nil or self:getQualityMode() <= 1 or type(values) ~= "table" then
        return false
    end
    local ft = RH_GrainQualityManager.resolveFillTypeIndex(fillType)
    local mType = ft ~= nil and RH_GrainQualityManager.resolveQualityMachineType(ft) or nil
    if ft == nil or mType == nil then
        return false
    end

    local hasMoist = isFiniteNumber(values.moisture)
    local hasImp = isFiniteNumber(values.impurity)
    local hasCrk = isFiniteNumber(values.cracked)
    if not hasMoist and not hasImp and not hasCrk then
        return false
    end

    local clampedMoist = nil
    if hasMoist then
        if mType == "root" or values.moisture <= 0.0 then
            clampedMoist = 0.0
        else
            clampedMoist = math.max(4.0, math.min(50.0, values.moisture))
        end
    end
    local clampedImp = hasImp and math.max(0.0, math.min(25.0, values.impurity)) or nil
    local clampedCrk = hasCrk and math.max(0.0, math.min(25.0, values.cracked)) or nil

    local storages = self:collectTargetStorages(storageOrPlaceable, farmId)
    local updated = false
    for _, st in ipairs(storages) do
        local sKey = self:resolveStorageKey(st)
        if sKey == nil then
            self:rebuildStorageKeyCache()
            sKey = self:resolveStorageKey(st)
        end
        if sKey ~= nil then
            local lvl = (st.getFillLevel ~= nil and st:getFillLevel(ft)) or 0.0
            local key = makeStorageKey(sKey, ft)
            local existing = self.storageBatches[key]
            if lvl > 0.5 or existing ~= nil then
                if existing == nil then
                    existing = {
                        storageKey = sKey,
                        fillType = ft,
                        moisture = 0.0,
                        impurity = RH_GrainQualityManager.STD_IMPURITY,
                        cracked = RH_GrainQualityManager.STD_CRACKED,
                        contractRatio = 0.0,
                        machineType = mType,
                        lastSyncTime = 0,
                        lastSyncImp = -1,
                        lastSyncCrk = -1,
                        lastSyncMoist = -1,
                    }
                    self.storageBatches[key] = existing
                end
                if clampedMoist ~= nil then
                    existing.moisture = clampedMoist
                end
                if clampedImp ~= nil then
                    existing.impurity = clampedImp
                end
                if clampedCrk ~= nil then
                    existing.cracked = clampedCrk
                end
                existing.machineType = mType
                self:broadcastStorageBatchIfNeeded(existing, false, st)
                updated = true
            end
        end
    end
    return updated
end

function RH_GrainQualityManager:transferBetweenStorages(srcTarget, dstTarget, fillType, liters, farmId)
    if g_server == nil or srcTarget == nil or dstTarget == nil or srcTarget == dstTarget
        or not isFiniteNumber(liters) or liters <= 0.01 then
        return 0.0
    end
    local ft = RH_GrainQualityManager.resolveFillTypeIndex(fillType)
    if ft == nil then
        return 0.0
    end
    local srcStorages = self:collectTargetStorages(srcTarget, farmId)
    local dstStorages = self:collectTargetStorages(dstTarget, farmId)
    local hasMulti = (#srcStorages > 1 or #dstStorages > 1)
    local qMode = self:getQualityMode()
    local qmType = RH_GrainQualityManager.resolveQualityMachineType(ft)
    local remaining = liters
    local totalMoved = 0.0

    for _, srcSt in ipairs(srcStorages) do
        if remaining <= 0.01 then
            break
        end
        local srcAvail = (srcSt.getFillLevel ~= nil and srcSt:getFillLevel(ft)) or 0.0
        if srcAvail > 0.01 then
            local srcFarm = getStorageOwnerFarmId(srcSt)
            for _, dstSt in ipairs(dstStorages) do
                if remaining <= 0.01 or srcAvail <= 0.01 then
                    break
                end
                local dstFarm = getStorageOwnerFarmId(dstSt)
                local sameFarmAllowed = (farmId ~= nil) or (not hasMulti)
                    or srcFarm == nil or dstFarm == nil or srcFarm == 0 or dstFarm == 0 or srcFarm == dstFarm
                if dstSt ~= srcSt and sameFarmAllowed
                    and (dstSt.getIsFillTypeSupported == nil or dstSt:getIsFillTypeSupported(ft)) then
                    local dstFree = (dstSt.getFreeCapacity ~= nil and dstSt:getFreeCapacity(ft)) or math.huge
                    local chunk = math.min(remaining, srcAvail, dstFree)
                    if chunk > 0.01 then
                        local srcBatch = (qMode > 1 and qmType ~= nil) and self:getStorageBatchForObject(srcSt, ft) or nil
                        local mType = (srcBatch and srcBatch.machineType) or qmType or "grain"
                        local srcMoist = (mType == "root") and 0.0 or ((srcBatch and srcBatch.moisture) or 0.0)
                        local srcImp = (srcBatch and srcBatch.impurity) or RH_GrainQualityManager.STD_IMPURITY
                        local srcCrk = (srcBatch and srcBatch.cracked) or RH_GrainQualityManager.STD_CRACKED
                        local srcContract = (srcBatch and srcBatch.contractRatio) or 0.0

                        local dstPrev = (dstSt.getFillLevel ~= nil and dstSt:getFillLevel(ft)) or 0.0
                        local pushedStack = false
                        local hookConsumed = false
                        if qMode > 1 and qmType ~= nil and self._dischargeStackTop < 8 then
                            self._dischargeStackTop = self._dischargeStackTop + 1
                            local slot = self._dischargeStack[self._dischargeStackTop]
                            slot.active = true
                            slot.hasBatch = true
                            slot.consumed = false
                            slot.fillType = ft
                            slot.moisture = srcMoist
                            slot.impurity = srcImp
                            slot.cracked = srcCrk
                            slot.contractRatio = srcContract
                            slot.machineType = mType
                            pushedStack = true
                        end

                        dstSt:setFillLevel(dstPrev + chunk, ft)

                        if pushedStack then
                            local slot = self._dischargeStack[self._dischargeStackTop]
                            hookConsumed = (slot.consumed == true)
                            slot.active = false
                            slot.hasBatch = false
                            slot.consumed = false
                            self._dischargeStackTop = self._dischargeStackTop - 1
                        end

                        local dstNew = (dstSt.getFillLevel ~= nil and dstSt:getFillLevel(ft)) or (dstPrev + chunk)
                        local moved = math.max(0.0, dstNew - dstPrev)
                        if moved > 0.01 then
                            if qMode > 1 and qmType ~= nil and not hookConsumed then
                                local dstKey = self:resolveStorageKey(dstSt)
                                if dstKey ~= nil then
                                    self:blendIntoStorage(
                                        dstKey, ft, dstPrev, moved,
                                        srcMoist, srcImp, srcCrk, srcContract, mType, dstSt
                                    )
                                end
                            end

                            local prevAccum = self._loadAccum.active
                            self._loadAccum.active = false
                            srcSt:setFillLevel(math.max(0.0, srcAvail - moved), ft)
                            self._loadAccum.active = prevAccum

                            local srcAfter = (srcSt.getFillLevel ~= nil and srcSt:getFillLevel(ft))
                                or math.max(0.0, srcAvail - moved)
                            if srcAfter <= 0.5 then
                                local srcKey = self:resolveStorageKey(srcSt)
                                if srcKey ~= nil then
                                    local kRem = makeStorageKey(srcKey, ft)
                                    if self.storageBatches[kRem] ~= nil then
                                        self.storageBatches[kRem] = nil
                                        local netIdRem = getNetObjId(srcSt)
                                        if g_server ~= nil and RH_ContainerQualityEvent ~= nil
                                            and netIdRem ~= nil and netIdRem > 0 then
                                            g_server:broadcastEvent(
                                                RH_ContainerQualityEvent.new(netIdRem, 0, ft, -1.0, 0, 0, 1),
                                                false
                                            )
                                        end
                                    end
                                end
                            end

                            totalMoved = totalMoved + moved
                            remaining = remaining - moved
                            srcAvail = math.max(0.0, srcAvail - moved)
                        end
                    end
                end
            end
        end
    end
    return totalMoved
end

-- ----------------------------------------------------------------------------
-- CONTRACT PROTECTION & ELEVATOR GRADING RECEIPT
-- ----------------------------------------------------------------------------

function RH_GrainQualityManager:isActiveHarvestContractDelivery(farmId, sellingStation, fillTypeIdx)
    local mm = g_missionManager
    if mm == nil or mm.missions == nil or farmId == nil or farmId <= 0 then
        return false
    end
    for _, mission in pairs(mm.missions) do
        if mission ~= nil and mission.farmId == farmId and mission.status == MissionStatus.RUNNING then
            local info = mission.fillType
            local mFt = (type(info) == "table" and info.index) or mission.fillTypeIndex or info
            if mFt == fillTypeIdx then
                local sp = mission.sellPoint or (mission.getSellPoint ~= nil and mission:getSellPoint())
                if sp ~= nil and sp == sellingStation then
                    local rem = nil
                    if mission.expectedLiters ~= nil and mission.depositedLiters ~= nil then
                        rem = mission.expectedLiters - mission.depositedLiters
                    end
                    if rem == nil or rem > 1.0 then
                        return true
                    end
                end
            end
        end
    end
    return false
end

function RH_GrainQualityManager:hasActiveHarvestContractForFillType(farmId, fillTypeIdx)
    local mm = g_missionManager
    if mm == nil or mm.missions == nil or farmId == nil or farmId <= 0 then
        return false
    end
    for _, mission in pairs(mm.missions) do
        if mission ~= nil and mission.farmId == farmId and mission.status == MissionStatus.RUNNING then
            local info = mission.fillType
            local mFt = (type(info) == "table" and info.index) or mission.fillTypeIndex or info
            if mFt == fillTypeIdx then
                local rem = nil
                if mission.expectedLiters ~= nil and mission.depositedLiters ~= nil then
                    rem = mission.expectedLiters - mission.depositedLiters
                end
                if rem == nil or rem > 1.0 then
                    return true
                end
            end
        end
    end
    return false
end

function RH_GrainQualityManager:accumulateSale(farmId, fillTypeIdx, liters, baseMoney, deltaMoney, impurityPct, crackedPct, moisturePct, mType, ignoredMoisture)
    if farmId == nil or farmId <= 0 then
        return
    end
    local saleKey = tostring(farmId) .. "_" .. tostring(fillTypeIdx or 0)
    local data = self._pendingSales[saleKey]
    if data == nil then
        data = {
            farmId = farmId,
            liters = 0.0,
            baseMoney = 0.0,
            deltaMoney = 0.0,
            bonusMoney = 0.0,
            penaltyMoney = 0.0,
            sumImp = 0.0,
            sumCrk = 0.0,
            sumMoist = 0.0,
            sumMoistLiters = 0.0,
            fillTypeIdx = fillTypeIdx or 0,
            mType = mType or "grain",
            ignoredMoisture = false,
            lastSellTime = 0,
        }
        self._pendingSales[saleKey] = data
    end
    data.farmId = farmId
    data.liters = data.liters + liters
    data.baseMoney = data.baseMoney + baseMoney
    data.deltaMoney = data.deltaMoney + deltaMoney
    if deltaMoney >= 0 then
        data.bonusMoney = (data.bonusMoney or 0.0) + deltaMoney
    else
        data.penaltyMoney = (data.penaltyMoney or 0.0) + deltaMoney
    end
    data.sumImp = data.sumImp + (impurityPct * liters)
    data.sumCrk = data.sumCrk + (crackedPct * liters)
    if (moisturePct or 0.0) > 0.1 then
        data.sumMoist = data.sumMoist + (moisturePct * liters)
        data.sumMoistLiters = data.sumMoistLiters + liters
    end
    data.fillTypeIdx = fillTypeIdx or 0
    data.mType = mType or "grain"
    data.ignoredMoisture = (ignoredMoisture == true)
    data.lastSellTime = g_time or 0
    self._hasPendingSales = true
end

function RH_GrainQualityManager:update(dt)
    if not self._hasPendingSales and not self._hasPendingStorageSync then
        return
    end

    if self._hasPendingStorageSync and g_server ~= nil then
        local syncNow = (g_currentMission and g_currentMission.time) or g_time or 0
        local keepStorageSync = false
        for _, entry in pairs(self.storageBatches) do
            if entry ~= nil and entry._syncPending == true then
                if (syncNow - (entry.lastSyncTime or 0)) >= 1500 then
                    self:broadcastStorageBatchIfNeeded(entry, true, nil)
                else
                    keepStorageSync = true
                end
            end
        end
        self._hasPendingStorageSync = keepStorageSync
    end

    if not self._hasPendingSales then
        return
    end

    local now = g_time or 0
    local keepPending = false

    for saleKey, data in pairs(self._pendingSales) do
        if data.liters > 0.01 then
            if (now - data.lastSellTime) >= RH_GrainQualityManager.RECEIPT_DEBOUNCE_MS then
                local farmId = data.farmId or 0
                local totalL = data.liters
                local avgImp = data.sumImp / totalL
                local avgCrk = data.sumCrk / totalL
                local avgMoist = (data.sumMoistLiters > 0.01) and (data.sumMoist / data.sumMoistLiters) or 0.0
                local ftName = (g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex)
                    and g_fillTypeManager:getFillTypeNameByIndex(data.fillTypeIdx) or nil
                local moistLim = (RH_MoistureAdapter and RH_MoistureAdapter.getCropMoistureLimit)
                    and RH_MoistureAdapter.getCropMoistureLimit(ftName, data.fillTypeIdx, data.mType, false) or 14.5
                local grade, _ = RH_CombineMemory.computeCropQualityGrade(avgImp, avgCrk, avgMoist, moistLim, data.ignoredMoisture)
                local effMod = (data.baseMoney > 0.01) and (data.deltaMoney / data.baseMoney) or 0.0
                local mCode = RH_GrainQualityManager.MACHINE_TYPE_TO_CODE[data.mType] or 1

                if g_currentMission ~= nil and g_currentMission.showMoneyChange ~= nil then
                    if (data.bonusMoney or 0.0) >= 0.5 and self.moneyTypeBonus ~= nil then
                        g_currentMission:showMoneyChange(self.moneyTypeBonus, nil, nil, farmId)
                    end
                    if (data.penaltyMoney or 0.0) <= -0.5 and self.moneyTypePenalty ~= nil then
                        g_currentMission:showMoneyChange(self.moneyTypePenalty, nil, nil, farmId)
                    end
                end

                local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
                if tracker ~= nil and tracker.recordElevatorQualityDelta ~= nil then
                    tracker:recordElevatorQualityDelta(farmId, data.deltaMoney, grade, totalL)
                end

                -- Show toast locally on SP / listen-server host if farm matches
                if g_currentMission ~= nil and g_currentMission:getIsClient() then
                    local localFarmId = (g_currentMission.getFarmId and g_currentMission:getFarmId()) or 0
                    if localFarmId == farmId then
                        self:showElevatorReceiptToast(data.fillTypeIdx, grade, effMod, data.deltaMoney, avgImp, avgCrk, mCode, data.ignoredMoisture)
                    end
                end

                -- Broadcast receipt toast to MP clients (sendLocal = false prevents double host toast)
                if g_server ~= nil and RH_ElevatorReceiptEvent ~= nil then
                    g_server:broadcastEvent(RH_ElevatorReceiptEvent.new(
                        farmId, data.fillTypeIdx, grade, effMod, data.deltaMoney,
                        avgImp, avgCrk, mCode, data.ignoredMoisture
                    ), false)
                end

                data.liters = 0.0
                data.baseMoney = 0.0
                data.deltaMoney = 0.0
                data.bonusMoney = 0.0
                data.penaltyMoney = 0.0
                data.sumImp = 0.0
                data.sumCrk = 0.0
                data.sumMoist = 0.0
                data.sumMoistLiters = 0.0
                data.lastSellTime = 0
            else
                keepPending = true
            end
        end
    end

    self._hasPendingSales = keepPending
end

function RH_GrainQualityManager:showElevatorReceiptToast(fillTypeIdx, grade, priceMod, deltaMoney, impurityPct, crackedPct, mTypeCode, ignoredMoisture)
    if g_currentMission == nil or g_currentMission.addIngameNotification == nil then
        return
    end
    local ftTitle = "Crop"
    if g_fillTypeManager ~= nil and g_fillTypeManager.getFillTypeByIndex ~= nil then
        local ft = g_fillTypeManager:getFillTypeByIndex(fillTypeIdx)
        if ft ~= nil then
            ftTitle = ft.title or ft.name or ftTitle
        end
    end

    local gIdx = math.max(1, math.min(4, math.floor(tonumber(grade) or 2)))
    local classLabel = getL10n("rh_quality_class_" .. tostring(gIdx), "Class " .. tostring(gIdx))
    local mType = RH_GrainQualityManager.CODE_TO_MACHINE_TYPE[mTypeCode or 1] or "grain"
    local impLbl, crkLbl = RH_GrainQualityManager.getQualityLabels(mType)
    local pctMod = math.floor((priceMod or 0.0) * 100.0 + ((priceMod or 0) >= 0 and 0.5 or -0.5))
    local moneyStr = formatMoneyValue(deltaMoney)

    local msg = ""
    local notifType = FSBaseMission.INGAME_NOTIFICATION_INFO
    if (deltaMoney or 0) > 0.5 or pctMod > 0 then
        msg = string.format(
            getL10n("rh_elevator_receipt_bonus", "%s — %s (+%d%%, +%s) | %s %.1f%% · %s %.1f%%"),
            ftTitle, classLabel, math.abs(pctMod), moneyStr, impLbl, impurityPct or 0.0, crkLbl, crackedPct or 0.0
        )
        notifType = FSBaseMission.INGAME_NOTIFICATION_OK
    elseif (deltaMoney or 0) < -0.5 or pctMod < 0 then
        msg = string.format(
            getL10n("rh_elevator_receipt_penalty", "%s — %s (%d%%, -%s) | %s %.1f%% · %s %.1f%%"),
            ftTitle, classLabel, pctMod, moneyStr, impLbl, impurityPct or 0.0, crkLbl, crackedPct or 0.0
        )
        notifType = FSBaseMission.INGAME_NOTIFICATION_CRITICAL
    else
        msg = string.format(
            getL10n("rh_elevator_receipt_standard", "%s — %s (0%%) | %s %.1f%% · %s %.1f%%"),
            ftTitle, classLabel, impLbl, impurityPct or 0.0, crkLbl, crackedPct or 0.0
        )
        notifType = FSBaseMission.INGAME_NOTIFICATION_INFO
    end

    g_currentMission:addIngameNotification(notifType, msg)
end

-- ----------------------------------------------------------------------------
-- PERSISTENCE & INITIAL MP SYNC
-- ----------------------------------------------------------------------------

function RH_GrainQualityManager:prune()
    -- Prune deleted or emptied vehicle compartments
    local vehicles = (g_currentMission and g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles)
        or (g_currentMission and g_currentMission.vehicles)
    if vehicles ~= nil then
        local byUid = {}
        for _, v in ipairs(vehicles) do
            if v ~= nil and type(v.uniqueId) == "string" and v.uniqueId ~= "" then
                byUid[v.uniqueId] = v
            end
        end
        for key, entry in pairs(self.vehicleBatches) do
            local veh = entry and byUid[entry.uid]
            local keep = false
            if veh ~= nil and veh.getFillUnitFillLevel ~= nil
                and RH_GrainQualityManager.resolveQualityMachineType(entry.fillType) ~= nil then
                local fl = veh:getFillUnitFillLevel(entry.fuIdx or 1) or 0
                local curFt = (veh.getFillUnitFillType ~= nil and veh:getFillUnitFillType(entry.fuIdx or 1)) or 0
                if fl > 1.0 and (curFt == 0 or curFt == entry.fillType) then
                    keep = true
                end
            end
            if not keep then
                self.vehicleBatches[key] = nil
            end
        end
    end

    -- Always drop non-crop/factory fillTypes from storage batches
    for key, entry in pairs(self.storageBatches) do
        if entry == nil or RH_GrainQualityManager.resolveQualityMachineType(entry.fillType) == nil then
            self.storageBatches[key] = nil
        end
    end

    -- Prune storage batches whose storage is empty or no longer present
    if self:isPlaceableCacheStale() then
        self:rebuildStorageKeyCache()
    end
    if self._storageScanDone then
        local keyToStorage = {}
        for st, sKey in pairs(self.storageKeyCache) do
            keyToStorage[sKey] = st
        end
        for key, entry in pairs(self.storageBatches) do
            local st = entry and keyToStorage[entry.storageKey]
            local keep = false
            if st ~= nil and st.getFillLevel ~= nil and (st:getFillLevel(entry.fillType) or 0) > 0.5 then
                keep = true
            end
            if not keep then
                self.storageBatches[key] = nil
            end
        end
    end
end

function RH_GrainQualityManager:saveToXMLFile(xmlFile, baseKey)
    if xmlFile == nil or xmlFile == 0 then
        return
    end
    self:prune()
    local rootKey = (baseKey or "realisticHarvesting") .. ".grainQuality"

    local cIdx = 0
    for _, entry in pairs(self.vehicleBatches) do
        if entry ~= nil and type(entry.uid) == "string" and entry.uid ~= "" and (entry.fillType or 0) > 0 then
            local k = string.format("%s.containers.container(%d)", rootKey, cIdx)
            local ftName = (g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex)
                and g_fillTypeManager:getFillTypeNameByIndex(entry.fillType) or ""
            setXMLString(xmlFile, k .. "#uniqueId", entry.uid)
            setXMLInt(xmlFile, k .. "#fillUnitIndex", math.max(1, math.floor(entry.fuIdx or 1)))
            setXMLInt(xmlFile, k .. "#fillType", math.floor(entry.fillType or 0))
            if ftName ~= "" then setXMLString(xmlFile, k .. "#fillTypeName", ftName) end
            setXMLFloat(xmlFile, k .. "#moisture", entry.moisture or 0.0)
            setXMLFloat(xmlFile, k .. "#impurity", entry.impurity or 0.0)
            setXMLFloat(xmlFile, k .. "#cracked", entry.cracked or 0.0)
            setXMLFloat(xmlFile, k .. "#contractRatio", entry.contractRatio or 0.0)
            setXMLString(xmlFile, k .. "#machineType", entry.machineType or "grain")
            cIdx = cIdx + 1
        end
    end

    local sIdx = 0
    for _, entry in pairs(self.storageBatches) do
        if entry ~= nil and type(entry.storageKey) == "string" and entry.storageKey ~= "" and (entry.fillType or 0) > 0 then
            local k = string.format("%s.storages.storage(%d)", rootKey, sIdx)
            local ftName = (g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex)
                and g_fillTypeManager:getFillTypeNameByIndex(entry.fillType) or ""
            setXMLString(xmlFile, k .. "#storageKey", entry.storageKey)
            setXMLInt(xmlFile, k .. "#fillType", math.floor(entry.fillType or 0))
            if ftName ~= "" then setXMLString(xmlFile, k .. "#fillTypeName", ftName) end
            setXMLFloat(xmlFile, k .. "#moisture", entry.moisture or 0.0)
            setXMLFloat(xmlFile, k .. "#impurity", entry.impurity or 0.0)
            setXMLFloat(xmlFile, k .. "#cracked", entry.cracked or 0.0)
            setXMLFloat(xmlFile, k .. "#contractRatio", entry.contractRatio or 0.0)
            setXMLString(xmlFile, k .. "#machineType", entry.machineType or "grain")
            sIdx = sIdx + 1
        end
    end
end

function RH_GrainQualityManager:loadFromXMLFile(xmlFile, baseKey)
    if xmlFile == nil or xmlFile == 0 then
        return false
    end
    local rootKey = (baseKey or "realisticHarvesting") .. ".grainQuality"
    self.vehicleBatches = {}
    self.storageBatches = {}

    local cIdx = 0
    local cKept = 0
    local cSkipped = 0
    while true do
        local k = string.format("%s.containers.container(%d)", rootKey, cIdx)
        if not hasXMLProperty(xmlFile, k .. "#uniqueId") then
            break
        end
        local uid = getXMLString(xmlFile, k .. "#uniqueId")
        local fuIdx = getXMLInt(xmlFile, k .. "#fillUnitIndex") or 1
        local ftName = getXMLString(xmlFile, k .. "#fillTypeName")
        local ft = 0
        if type(ftName) == "string" and ftName ~= "" and g_fillTypeManager and g_fillTypeManager.getFillTypeIndexByName then
            ft = g_fillTypeManager:getFillTypeIndexByName(ftName) or 0
        end
        if ft <= 0 then
            ft = getXMLInt(xmlFile, k .. "#fillType") or 0
        end
        local resolvedMt = (ft > 0) and RH_GrainQualityManager.resolveQualityMachineType(ft) or nil
        if type(uid) == "string" and uid ~= "" and ft > 0 and resolvedMt ~= nil then
            self.vehicleBatches[makeVehicleKey(uid, fuIdx)] = {
                uid = uid,
                fuIdx = fuIdx,
                fillType = ft,
                moisture = getXMLFloat(xmlFile, k .. "#moisture") or 0.0,
                impurity = getXMLFloat(xmlFile, k .. "#impurity") or 0.0,
                cracked = getXMLFloat(xmlFile, k .. "#cracked") or 0.0,
                contractRatio = getXMLFloat(xmlFile, k .. "#contractRatio") or 0.0,
                machineType = resolvedMt,
                lastSyncTime = 0,
                lastSyncImp = -1,
                lastSyncCrk = -1,
                lastSyncMoist = -1,
            }
            cKept = cKept + 1
        else
            cSkipped = cSkipped + 1
        end
        cIdx = cIdx + 1
    end

    local sIdx = 0
    local sKept = 0
    local sSkipped = 0
    while true do
        local k = string.format("%s.storages.storage(%d)", rootKey, sIdx)
        if not hasXMLProperty(xmlFile, k .. "#storageKey") then
            break
        end
        local sKey = getXMLString(xmlFile, k .. "#storageKey")
        local ftName = getXMLString(xmlFile, k .. "#fillTypeName")
        local ft = 0
        if type(ftName) == "string" and ftName ~= "" and g_fillTypeManager and g_fillTypeManager.getFillTypeIndexByName then
            ft = g_fillTypeManager:getFillTypeIndexByName(ftName) or 0
        end
        if ft <= 0 then
            ft = getXMLInt(xmlFile, k .. "#fillType") or 0
        end
        local resolvedMt = (ft > 0) and RH_GrainQualityManager.resolveQualityMachineType(ft) or nil
        if type(sKey) == "string" and sKey ~= "" and ft > 0 and resolvedMt ~= nil then
            self.storageBatches[makeStorageKey(sKey, ft)] = {
                storageKey = sKey,
                fillType = ft,
                moisture = getXMLFloat(xmlFile, k .. "#moisture") or 0.0,
                impurity = getXMLFloat(xmlFile, k .. "#impurity") or 0.0,
                cracked = getXMLFloat(xmlFile, k .. "#cracked") or 0.0,
                contractRatio = getXMLFloat(xmlFile, k .. "#contractRatio") or 0.0,
                machineType = resolvedMt,
            }
            sKept = sKept + 1
        else
            sSkipped = sSkipped + 1
        end
        sIdx = sIdx + 1
    end

    if cSkipped > 0 or sSkipped > 0 then
        rh_log(string.format("RH [Quality]: Restored %d container and %d storage batches (pruned %d container, %d storage non-crop entries)", cKept, sKept, cSkipped, sSkipped))
    else
        rh_log(string.format("RH [Quality]: Restored %d container batches and %d storage batches", cKept, sKept))
    end
    return true
end

function RH_GrainQualityManager:sendInitialStateToClient(connection)
    if connection == nil or RH_ContainerQualityEvent == nil then
        return
    end
    if self:isPlaceableCacheStale() then
        self:rebuildStorageKeyCache()
    end
    self:prune()
    local entries = {}
    for _, entry in pairs(self.vehicleBatches) do
        if entry ~= nil and type(entry.uid) == "string" and entry.uid ~= "" and (entry.fillType or 0) > 0 then
            local veh = findVehicleByUniqueId(entry.uid)
            local netId = getNetObjId(veh)
            if netId ~= nil and netId > 0 then
                table.insert(entries, {
                    netObjId = netId,
                    fuIdx = entry.fuIdx or 1,
                    fillType = entry.fillType,
                    moisture = entry.moisture or 0.0,
                    impurity = entry.impurity or 0.0,
                    cracked = entry.cracked or 0.0,
                    mTypeCode = RH_GrainQualityManager.MACHINE_TYPE_TO_CODE[entry.machineType] or 1,
                })
            end
        end
    end
    for _, entry in pairs(self.storageBatches) do
        if entry ~= nil and type(entry.storageKey) == "string" and entry.storageKey ~= "" and (entry.fillType or 0) > 0 then
            local st = self:resolveStorageByKey(entry.storageKey)
            local netId = getNetObjId(st)
            if netId ~= nil and netId > 0 then
                table.insert(entries, {
                    netObjId = netId,
                    fuIdx = 0,
                    fillType = entry.fillType,
                    moisture = entry.moisture or 0.0,
                    impurity = entry.impurity or 0.0,
                    cracked = entry.cracked or 0.0,
                    mTypeCode = RH_GrainQualityManager.MACHINE_TYPE_TO_CODE[entry.machineType] or 1,
                })
            end
        end
    end
    if #entries > 0 then
        connection:sendEvent(RH_ContainerQualityEvent.new(entries))
    end
end

-- ----------------------------------------------------------------------------
-- GLOBAL ENGINE HOOKS (INSTALLED ONCE BEFORE TypeManager.validateTypes)
-- ----------------------------------------------------------------------------

