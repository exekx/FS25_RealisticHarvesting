-- ============================================================================
-- RH_MoistureMap.lua
-- Realistic Harvesting Mod - Informative 2-Layer Moisture Heatmap Engine (FS25)
-- ============================================================================
-- EN: Builds a native GPU 2048x2048 DensityMapVisualizationOverlay backed by
--     8-bit adaptive-range static spatial anomaly BitVectorMaps (255 bins)
--     clipped in C++ at full FieldDensityMap.GROUND_TYPE resolution during
--     the one-time bake. Weather shifts recolor the 255-entry GPU lookup
--     table instantly with zero Lua cell re-baking.
-- UA: Будує нативний GPU-оверлей 2048x2048 зі статичним 8-бітним BitVectorMap
--     (255 адаптивних рівнів рельєфу й ґрунту) та обрізкою по пікселях орного
--     ґрунту під час одноразового запікання. Зміна погоди миттєво перефарбовує
--     GPU-палітру.
-- ============================================================================

RH_MoistureMap = {}
local RH_MoistureMap_mt = Class(RH_MoistureMap)

RH_MoistureMap.LAYER_CROP = 1
RH_MoistureMap.LAYER_SURFACE = 1
RH_MoistureMap.LAYER_SOIL = 2
RH_MoistureMap.LAYER_FIELDS = 3
RH_MoistureMap.LAYER_COUNT = 3

-- 31 quantized display gradient steps & 255 adaptive static spatial anomaly bins (8-bit BitVectorMap; 0 = transparent)
RH_MoistureMap.GRADIENT_STEPS = 31
RH_MoistureMap.STATIC_BITS = 8
RH_MoistureMap.STATIC_BINS = 255

local STATIC_SURF_MIN = -0.95
local STATIC_SURF_MAX = 1.10
local STATIC_SURF_SPAN = STATIC_SURF_MAX - STATIC_SURF_MIN
local STATIC_SOIL_MIN = -16.0
local STATIC_SOIL_MAX = 19.0
local STATIC_SOIL_SPAN = STATIC_SOIL_MAX - STATIC_SOIL_MIN

local COARSE_RELIEF_RINGS = {
    { 15.0, 0.50 },
    { 45.0, 0.35 },
    { 90.0, 0.15 },
}

local COARSE_RING_DIRS = {}
for i = 0, 7 do
    local a = i * (math.pi * 0.25)
    COARSE_RING_DIRS[i + 1] = { math.cos(a), math.sin(a) }
end

-- 5 FS25 linear-space landscape surface wetness anchors (Golden -> Green -> Teal -> Blue -> Navy)
RH_MoistureMap.CROP_COLORS = {
    [1] = { 0.70, 0.39, 0.04 }, -- Dry / Golden
    [2] = { 0.06, 0.44, 0.06 }, -- Moderate / Optimal Green
    [3] = { 0.02, 0.39, 0.39 }, -- Damp / Dew Teal
    [4] = { 0.01, 0.13, 0.59 }, -- Wet Cobalt
    [5] = { 0.01, 0.02, 0.19 }, -- Saturated Deep Navy
}

-- 4 FS25 linear-space field category anchors for Layer 3 ("My Fields" - GPS Terminal style)
RH_MoistureMap.FIELD_COLORS = {
    [1] = { 0.02, 0.48, 0.17 }, -- Single Owned Field (emerald)
    [2] = { 0.01, 0.49, 0.63 }, -- Merged / Expanded Field (cyan/teal)
    [3] = { 0.33, 0.16, 0.81 }, -- Custom Plowed Field (violet)
    [4] = { 0.79, 0.32, 0.01 }, -- Active Contract Field (amber)
}

RH_MoistureMap.FIELD_BORDER_COLORS = {
    [1] = { 0.08, 0.74, 0.32 }, -- Crisp border emerald
    [2] = { 0.09, 0.69, 0.84 }, -- Crisp border cyan
    [3] = { 0.50, 0.32, 0.92 }, -- Crisp border violet
    [4] = { 1.00, 0.54, 0.07 }, -- Crisp border amber
}
-- 5 FS25 linear-space soil hydrology anchors (Sand -> Green -> Teal -> Blue -> Deep Navy)
RH_MoistureMap.SOIL_COLORS = {
    [1] = { 0.67, 0.38, 0.09 }, -- Dry Soil (warm sand)
    [2] = { 0.12, 0.40, 0.06 }, -- Optimal Soil (natural green)
    [3] = { 0.02, 0.34, 0.33 }, -- Moist Soil (teal)
    [4] = { 0.01, 0.10, 0.40 }, -- Sticky Soil (ocean blue)
    [5] = { 0.01, 0.02, 0.10 }, -- Muddy / Saturated (deep navy)
}

local function buildGradientPalette(anchors, steps)
    local grad = {}
    local n = #anchors
    for i = 1, steps do
        local u = (i - 1) / (steps - 1)
        local scaled = u * (n - 1)
        local idx0 = math.floor(scaled) + 1
        local idx1 = math.min(n, idx0 + 1)
        local t = scaled - (idx0 - 1)
        local c0 = anchors[idx0]
        local c1 = anchors[idx1]
        grad[i] = {
            c0[1] + (c1[1] - c0[1]) * t,
            c0[2] + (c1[2] - c0[2]) * t,
            c0[3] + (c1[3] - c0[3]) * t,
        }
    end
    return grad
end

local function clamp(val, lo, hi)
    if val < lo then
        return lo
    elseif val > hi then
        return hi
    end
    return val
end

local function sampleAnchorColor(anchors, norm)
    local n = #anchors
    local u = clamp(norm or 0.0, 0.0, 1.0)
    local scaled = u * (n - 1)
    local idx0 = math.floor(scaled) + 1
    local idx1 = math.min(n, idx0 + 1)
    local t = scaled - (idx0 - 1)
    local c0 = anchors[idx0]
    local c1 = anchors[idx1]
    return c0[1] + (c1[1] - c0[1]) * t,
           c0[2] + (c1[2] - c0[2]) * t,
           c0[3] + (c1[3] - c0[3]) * t
end

RH_MoistureMap.CROP_GRADIENT = buildGradientPalette(RH_MoistureMap.CROP_COLORS, RH_MoistureMap.GRADIENT_STEPS)
RH_MoistureMap.SOIL_GRADIENT = buildGradientPalette(RH_MoistureMap.SOIL_COLORS, RH_MoistureMap.GRADIENT_STEPS)

local BAKE_BUDGET_SEC = 0.0045
local BG_BAKE_BUDGET_SEC = 0.0014
local PREWARM_DELAY_MS = 4500
local BG_FIELD_MIN_INTERVAL_MS = 30000
local AUTO_REFRESH_MS = 60000
local OVERLAY_ALPHA = 0.92

local function nowSec()
    if getTimeSec ~= nil then
        return getTimeSec()
    end
    return (g_time or 0) * 0.001
end

RH_MoistureMap._nowSec = nowSec
local function resolveActiveFarmId()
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
    if farmId == nil and RH_Api ~= nil and RH_Api.getActiveFarmId ~= nil then
        farmId = RH_Api.getActiveFarmId()
    end
    farmId = tonumber(farmId) or 1

    if farmId == 0 or (FarmManager ~= nil and farmId == FarmManager.SPECTATOR_FARM_ID) then
        local isMp = (g_currentMission ~= nil and g_currentMission.missionDynamicInfo ~= nil and g_currentMission.missionDynamicInfo.isMultiplayer == true)
        return isMp and 0 or 1
    end
    return farmId
end

RH_MoistureMap._resolveActiveFarmId = resolveActiveFarmId

function RH_MoistureMap.getPalette(layer)
    if layer == RH_MoistureMap.LAYER_FIELDS then
        return RH_MoistureMap.FIELD_COLORS
    elseif layer == RH_MoistureMap.LAYER_SOIL then
        return RH_MoistureMap.SOIL_COLORS
    end
    return RH_MoistureMap.CROP_COLORS
end

function RH_MoistureMap.getTierColor(layer, tier)
    local palette = RH_MoistureMap.getPalette(layer)
    return palette[tier] or palette[1]
end

function RH_MoistureMap.new()
    local self = setmetatable({}, RH_MoistureMap_mt)

    self.activeLayer = RH_MoistureMap.LAYER_CROP
    self.isInitialized = false

    self.terrainSize = 2048
    self.terrainNode = nil
    self.gridSize = 512
    self.cellSize = 2048 / 512
    self.coarseSize = 128
    self.coarseCellSize = 16.0

    -- Native GPU BitVectorMap + DensityMapVisualizationOverlay pipeline
    self.useNativeOverlay = false
    self.bitMapResolution = 2048
    self.visResolution = 2048
    self.surfaceBitMap = nil
    self.soilBitMap = nil
    self.surfaceModifier = nil
    self.soilModifier = nil
    self.groundTypeFilter = nil
    self.visOverlay = nil
    self._visGenerating = false
    self._visReady = false
    self._visLayer = nil
    self._lutRecolorCount = 0

    -- Layer 3 (My Fields) native GPU BitVectorMap + dual fill/border visualization overlays
    self.fieldsBitMap = nil
    self.fieldsModifier = nil
    self.fieldsFillVisOverlay = nil
    self.fieldsBorderVisOverlay = nil
    self._fieldsVisGenerating = false
    self._fieldsVisReady = false
    self._fieldsBakedVersion = -1
    self._fieldsPresentCats = { false, false, false, false }
    self._fieldsPass1Job = nil
    self._fieldsBorderJob = nil
    self._fieldRow = {}
    self._fieldsSpans = {}
    self._fieldsSpanCount = 0

    -- Adaptive per-map 8-bit static spatial offset bounds (recomputed in precomputeCoarseGrid)
    self._staticSurfMin = STATIC_SURF_MIN
    self._staticSurfSpan = STATIC_SURF_SPAN
    self._staticSoilMin = STATIC_SOIL_MIN
    self._staticSoilSpan = STATIC_SOIL_SPAN
    self._staticSurfVals = {}
    self._staticSoilVals = {}
    self:rebuildStaticBinTables()

    -- Direct FieldDensityMap.GROUND_TYPE bitmask handle (cursor & fallback clipping)
    self.groundTypeMapId = nil
    self.groundTypeMask = nil

    -- Fallback 2D RLE pixel overlay
    self.spanOverlay = nil
    self.spanOverlayId = nil
    self._rlePalette = {}
    self._rlePaletteLayer = nil

    -- Static coarse (128x128) terrain relief, aspect, soil texture offset & height cache
    self.coarseRelief = {}
    self.coarseNorthSlope = {}
    self.coarseSoilTex = {}
    self.coarseHeight = {}
    self._coarseBakedOnce = false
    self._coarseSoilMapPresent = false

    self._elevSum = 0.0
    self._elevCount = 0
    self._minFieldY = nil
    self._maxFieldY = nil
    self.meanFieldY = 0.0
    self._elevBakedOnce = false

    -- Reusable per-row scratch buffers for RLE span compression
    self._cropRow = {}
    self._soilRow = {}

    -- Reusable flat numeric RLE span buffers for fallback rendering: { ix0, ix1, iz, level, ... }
    self._cropSpans = {}
    self._cropSpanCount = 0
    self._soilSpans = {}
    self._soilSpanCount = 0

    -- Incremental bake state
    self.isBaking = false
    self.bakeRow = 0
    self.bakeCol = 0
    self.hasBakedOnce = false
    self.lastBakeTimeMs = -1

    self.lastBakedStraw = -1.0
    self.lastBakedGrain = -1.0
    self.lastBakedSoil = -1.0

    -- Diagnostics
    self._bakeFieldCells = 0
    self._bakeCropCells = 0
    self._bakeSoilCells = 0
    self._loggedFirstBake = false

    self._lastDrawCalls = 0
    self._lastMapX = 0
    self._lastMapY = 0
    self._lastMapW = 0
    self._lastMapH = 0

    self.isMenuOpen = false
    self._prewarmDone = false
    self._fieldsPrewarmed = false
    self._prewarmStage = 0
    self._prewarmTimerMs = 0
    self._bgMoistureDirty = false
    self._lastBgFieldRefreshMs = 0
    self._lastUpdateTimeMs = -1

    if g_messageCenter ~= nil and MessageType ~= nil then
        if MessageType.HOUR_CHANGED ~= nil then
            g_messageCenter:subscribe(MessageType.HOUR_CHANGED, self.onHourChanged, self)
        end
        if MessageType.CURRENT_MISSION_LOADED ~= nil then
            g_messageCenter:subscribeOneshot(MessageType.CURRENT_MISSION_LOADED, self.onCurrentMissionLoaded, self)
        end
        if MessageType.CURRENT_MISSION_START ~= nil then
            g_messageCenter:subscribeOneshot(MessageType.CURRENT_MISSION_START, self.onCurrentMissionStart, self)
        end
    end

    self._consoleCmdRegistered = false
    if addConsoleCommand ~= nil then
        addConsoleCommand("rhMapMode", "Inspect Moisture Heatmap diagnostics or force rebake [rebuild]", "consoleCommandMapMode", self)
        self._consoleCmdRegistered = true
    end

    return self
end

function RH_MoistureMap:setMenuOpen(isOpen)
    self.isMenuOpen = (isOpen == true)
end

function RH_MoistureMap:tryStartBackgroundMoistureBake(isHourEvent)
    if not self.isInitialized or not self._prewarmDone then
        return
    end
    local busy = (self.isBaking or self._fieldsPass1Job ~= nil or self._fieldsBorderJob ~= nil
        or self._fieldsVisGenerating or self._visGenerating)
    local forceInitialSync = (self._awaitingInitialClientSync == true)
    if forceInitialSync then
        self._awaitingInitialClientSync = false
        if self:isMoistureEnabled() then
            if self.hasBakedOnce then
                if self.isMenuOpen and self.activeLayer ~= RH_MoistureMap.LAYER_FIELDS and not busy then
                    self:recolorForWeather(self.activeLayer)
                else
                    self._bgMoistureDirty = true
                end
                return
            end
            if not busy then
                self._bgMoistureDirty = false
                self:startBake()
                return
            end
        end
    end
    if not self:isMoistureEnabled() or not self.hasBakedOnce then
        self._bgMoistureDirty = false
        return
    end
    -- Zero background CPU/GPU work while driving: defer LUT recolor until the map screen is opened
    if not self.isMenuOpen then
        self._bgMoistureDirty = true
        return
    end
    if busy then
        if isHourEvent then
            self._bgMoistureDirty = true
        end
        return
    end

    local nowMs = g_time or 0
    local sinceLastBake = nowMs - (self.lastBakeTimeMs or 0)
    local sys = self:getMoistureSystem()
    local straw = sys and sys.strawWetness or 0.0
    local grain = sys and sys.cropRainRetention or 0.0
    local soil = sys and sys.soilWetness or 0.0

    if self.activeLayer ~= RH_MoistureMap.LAYER_FIELDS and sinceLastBake >= 500 then
        if isHourEvent or self._bgMoistureDirty == true
            or math.abs(straw - self.lastBakedStraw) >= 0.01
            or math.abs(grain - self.lastBakedGrain) >= 0.01
            or math.abs(soil - self.lastBakedSoil) >= 0.01 then
            self:recolorForWeather(self.activeLayer)
        end
    elseif isHourEvent then
        self._bgMoistureDirty = true
    end
end

function RH_MoistureMap:onMoistureStateChanged()
    self:tryStartBackgroundMoistureBake(false)
end

function RH_MoistureMap:onHourChanged()
    self._bgMoistureDirty = true
    self:tryStartBackgroundMoistureBake(true)
end

function RH_MoistureMap:delete()
    if g_messageCenter ~= nil then
        g_messageCenter:unsubscribeAll(self)
    end
    if self._consoleCmdRegistered and removeConsoleCommand ~= nil then
        removeConsoleCommand("rhMapMode")
        self._consoleCmdRegistered = false
    end

    if self.fieldsFillVisOverlay ~= nil and delete ~= nil then
        delete(self.fieldsFillVisOverlay)
    end
    if self.fieldsBorderVisOverlay ~= nil and delete ~= nil then
        delete(self.fieldsBorderVisOverlay)
    end
    if self.fieldsBitMap ~= nil and delete ~= nil then
        delete(self.fieldsBitMap)
    end
    if self.visOverlay ~= nil and delete ~= nil then
        delete(self.visOverlay)
    end
    if self.surfaceBitMap ~= nil and delete ~= nil then
        delete(self.surfaceBitMap)
    end
    if self.soilBitMap ~= nil and delete ~= nil then
        delete(self.soilBitMap)
    end
    self.fieldsFillVisOverlay = nil
    self.fieldsBorderVisOverlay = nil
    self.fieldsBitMap = nil
    self.fieldsModifier = nil
    self._fieldsVisGenerating = false
    self._fieldsVisReady = false
    self._fieldsBakedVersion = -1
    self._fieldsPresentCats = { false, false, false, false }
    self._fieldsPass1Job = nil
    self._fieldsBorderJob = nil
    self.visOverlay = nil
    self.surfaceBitMap = nil
    self.soilBitMap = nil
    self.surfaceModifier = nil
    self.soilModifier = nil
    self.groundTypeFilter = nil
    self.useNativeOverlay = false
    self._visGenerating = false
    self._visReady = false
    self._visLayer = nil
    self._lutRecolorCount = 0

    if self.spanOverlay ~= nil then
        if self.spanOverlay.delete ~= nil then
            self.spanOverlay:delete()
        end
        self.spanOverlay = nil
        self.spanOverlayId = nil
    end

    self.groundTypeMapId = nil
    self.groundTypeMask = nil

    self.coarseRelief = {}
    self.coarseNorthSlope = {}
    self.coarseSoilTex = {}
    self.coarseHeight = {}
    self._coarseBakedOnce = false
    self._coarseSoilMapPresent = false
    self._rlePalette = {}
    self._rlePaletteLayer = nil
    self._staticSurfMin = STATIC_SURF_MIN
    self._staticSurfSpan = STATIC_SURF_SPAN
    self._staticSoilMin = STATIC_SOIL_MIN
    self._staticSoilSpan = STATIC_SOIL_SPAN
    self._staticSurfVals = {}
    self._staticSoilVals = {}
    self._elevSum = 0.0
    self._elevCount = 0
    self._minFieldY = nil
    self._maxFieldY = nil
    self.meanFieldY = 0.0
    self._elevBakedOnce = false

    self._cropRow = {}
    self._soilRow = {}
    self._fieldRow = {}
    self._cropSpans = {}
    self._soilSpans = {}
    self._fieldsSpans = {}
    self._cropSpanCount = 0
    self._soilSpanCount = 0
    self._fieldsSpanCount = 0

    self.isInitialized = false
    self.isBaking = false
    self.bakeRow = 0
    self.bakeCol = 0
    self.hasBakedOnce = false
end

function RH_MoistureMap:isMoistureEnabled()
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    if settings and settings.enableMoisture == false then
        return false
    end
    return true
end

function RH_MoistureMap:isUsingExternalSource()
    if RH_MoistureAdapter and RH_MoistureAdapter.isUsingExternalProvider then
        return RH_MoistureAdapter.isUsingExternalProvider()
    end
    return false
end

function RH_MoistureMap:getMoistureSystem()
    return g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem or nil
end

function RH_MoistureMap:ensureInitialized()
    if self.isInitialized then
        return true
    end

    local terrainNode = g_terrainNode or (g_currentMission and g_currentMission.terrainRootNode)
    if terrainNode == nil then
        return false
    end

    local terrainSize = (g_currentMission and g_currentMission.terrainSize)
        or (getTerrainSize and getTerrainSize(terrainNode))
        or 2048
    if type(terrainSize) ~= "number" or terrainSize <= 0 then
        terrainSize = 2048
    end
    self.terrainSize = terrainSize
    self.terrainNode = terrainNode
    self.coarseSize = 128
    self.coarseCellSize = self.terrainSize / self.coarseSize

    self.groundTypeMapId = nil
    self.groundTypeMask = nil
    local groundTypeFirstCh, groundTypeNumCh = 0, 0
    local fgs = g_currentMission and g_currentMission.fieldGroundSystem
    if fgs ~= nil and fgs.getDensityMapData ~= nil and FieldDensityMap ~= nil and FieldDensityMap.GROUND_TYPE ~= nil and bit32 ~= nil then
        local mapId, firstCh, numCh = fgs:getDensityMapData(FieldDensityMap.GROUND_TYPE)
        if mapId ~= nil and mapId ~= 0 and firstCh ~= nil and numCh ~= nil and numCh > 0 then
            self.groundTypeMapId = mapId
            groundTypeFirstCh = firstCh
            groundTypeNumCh = numCh
            self.groundTypeMask = bit32.lshift(bit32.lshift(1, numCh) - 1, firstCh)
        end
    end

    -- Attempt native GPU 2048x2048 BitVectorMap + DensityMapVisualizationOverlay initialization
    self.useNativeOverlay = false
    if self.groundTypeMapId ~= nil
        and createBitVectorMap ~= nil and loadBitVectorMapNew ~= nil
        and DensityMapModifier ~= nil and DensityMapFilter ~= nil and DensityCoordType ~= nil
        and DensityValueCompareType ~= nil and createDensityMapVisualizationOverlay ~= nil
        and resetDensityMapVisualizationOverlay ~= nil and setDensityMapVisualizationOverlayStateColor ~= nil
        and generateDensityMapVisualizationOverlay ~= nil and getIsDensityMapVisualizationOverlayReady ~= nil then

        local visRes = 2048
        if Utils ~= nil and Utils.getPerformanceClassId ~= nil and GS_PROFILE_LOW ~= nil and Utils.getPerformanceClassId() <= GS_PROFILE_LOW then
            visRes = 1024
        end
        self.visResolution = visRes
        self.bitMapResolution = visRes

        self.surfaceBitMap = createBitVectorMap("rhMoistureSurface")
        self.soilBitMap = createBitVectorMap("rhMoistureSoil")
        if self.surfaceBitMap ~= nil and self.surfaceBitMap ~= 0 and self.soilBitMap ~= nil and self.soilBitMap ~= 0 then
            loadBitVectorMapNew(self.surfaceBitMap, self.bitMapResolution, self.bitMapResolution, RH_MoistureMap.STATIC_BITS, false)
            loadBitVectorMapNew(self.soilBitMap, self.bitMapResolution, self.bitMapResolution, RH_MoistureMap.STATIC_BITS, false)

            self.surfaceModifier = DensityMapModifier.new(self.surfaceBitMap, 0, RH_MoistureMap.STATIC_BITS, terrainNode)
            self.soilModifier = DensityMapModifier.new(self.soilBitMap, 0, RH_MoistureMap.STATIC_BITS, terrainNode)
            -- Avoid GIANTS Engine 10 TiledBitmapOperationCompiler allocReg overflow when filter resolution > 4x target BitVectorMap (e.g. 16384/2048 or 8192/1024).
            local groundMapSize = (getDensityMapSize ~= nil and self.groundTypeMapId ~= nil) and getDensityMapSize(self.groundTypeMapId) or 0
            self.groundMapResolution = groundMapSize
            if groundMapSize == 0 or groundMapSize <= (self.bitMapResolution * 4) then
                self.groundTypeFilter = DensityMapFilter.new(self.groundTypeMapId, groundTypeFirstCh, groundTypeNumCh)
                self.groundTypeFilter:setValueCompareParams(DensityValueCompareType.GREATER, 0)
            else
                self.groundTypeFilter = nil
            end
            self.visOverlay = createDensityMapVisualizationOverlay("rhMoistureVis", visRes, visRes)

            self.fieldsBitMap = createBitVectorMap("rhFieldsVisMap")
            if self.fieldsBitMap ~= nil and self.fieldsBitMap ~= 0 then
                loadBitVectorMapNew(self.fieldsBitMap, visRes, visRes, 5, false)
                self.fieldsModifier = DensityMapModifier.new(self.fieldsBitMap, 0, 5, terrainNode)
                self.fieldsFillVisOverlay = createDensityMapVisualizationOverlay("rhFieldsFillVis", visRes, visRes)
                self.fieldsBorderVisOverlay = createDensityMapVisualizationOverlay("rhFieldsBorderVis", visRes, visRes)
            end

            if self.visOverlay ~= nil and self.visOverlay ~= 0 then
                self.useNativeOverlay = true
                self.gridSize = 512
                self.cellSize = self.terrainSize / self.gridSize
            end
        end
    end

    if not self.useNativeOverlay then
        self.gridSize = (terrainSize <= 2048) and 1024 or 512
        self.cellSize = self.terrainSize / self.gridSize
        if Overlay ~= nil and self.spanOverlay == nil then
            self.spanOverlay = Overlay.new("dataS/menu/base/graph_pixel.png", 0, 0, 1, 1)
            if self.spanOverlay ~= nil and self.spanOverlay.overlayId ~= nil and self.spanOverlay.overlayId ~= 0 then
                self.spanOverlayId = self.spanOverlay.overlayId
            end
        end
    end

    self._bakeFieldCells = 0
    self._bakeCropCells = 0
    self._bakeSoilCells = 0

    for i = 1, self.gridSize do
        self._cropRow[i] = 0
        self._soilRow[i] = 0
    end

    self.isInitialized = true
    return true
end

function RH_MoistureMap:getBakeProgress()
    if not self.isBaking then
        return self.hasBakedOnce and 1.0 or 0.0
    end
    if self.gridSize <= 0 then
        return 0.0
    end
    local progress = ((self.bakeRow or 0) + (self.bakeCol or 0) / self.gridSize) / self.gridSize
    return math.max(0.0, math.min(1.0, progress))
end

function RH_MoistureMap:getQualitativeConditionKey()
    local sys = self:getMoistureSystem()
    if sys == nil then
        return "rh_map_cond_dry"
    end
    if sys.lastIsRaining or (sys.lastPrecipIntensity or 0) > 0.03 then
        return "rh_map_cond_rain"
    end
    if (sys.soilFrost or 0.0) >= 0.28 then
        return "rh_map_cond_frozen"
    end
    local straw = sys.strawWetness or 0.0
    local delta = sys.lastStrawDeltaPerHour or 0.0
    if straw >= 0.45 then
        if delta < -0.05 then
            return "rh_map_cond_drying"
        end
        return "rh_map_cond_dew"
    end
    if (sys.cropRainRetention or 0.0) >= 0.25 or straw >= 0.22 then
        return "rh_map_cond_drying"
    end
    if (sys.drynessIndex or 0.0) >= 0.55 and straw < 0.22 and (sys.cropRainRetention or 0.0) < 0.10 then
        return "rh_map_cond_overdry"
    end
    return "rh_map_cond_dry"
end

local function isFieldGroundAt(self, wx, wz)
    if self.groundTypeMapId ~= nil and self.groundTypeMask ~= nil and getDensityAtWorldPos ~= nil and bit32 ~= nil then
        return bit32.band(getDensityAtWorldPos(self.groundTypeMapId, wx, 0, wz), self.groundTypeMask) ~= 0
    end
    return FSDensityMapUtil ~= nil
        and FSDensityMapUtil.getFieldDataAtWorldPosition ~= nil
        and FSDensityMapUtil.getFieldDataAtWorldPosition(wx, 0, wz) == true
end
RH_MoistureMap.isFieldGroundAt = isFieldGroundAt

function RH_MoistureMap:rebuildStaticBinTables()
    local surfVals = self._staticSurfVals
    local soilVals = self._staticSoilVals
    local sMin = self._staticSurfMin
    local sSpan = self._staticSurfSpan
    local lMin = self._staticSoilMin
    local lSpan = self._staticSoilSpan
    local invMax = 1.0 / (RH_MoistureMap.STATIC_BINS - 1)
    for bin = 1, RH_MoistureMap.STATIC_BINS do
        local u = (bin - 1) * invMax
        surfVals[bin] = sMin + u * sSpan
        soilVals[bin] = lMin + u * lSpan
    end
end

local function encodeStaticSurface(self, val)
    local u = clamp(((val or 0.0) - self._staticSurfMin) / self._staticSurfSpan, 0.0, 1.0)
    return math.floor(u * (RH_MoistureMap.STATIC_BINS - 1) + 0.5) + 1
end

local function encodeStaticSoil(self, val)
    local u = clamp(((val or 0.0) - self._staticSoilMin) / self._staticSoilSpan, 0.0, 1.0)
    return math.floor(u * (RH_MoistureMap.STATIC_BINS - 1) + 0.5) + 1
end

local function classifySurfaceLevel(surfaceIndex)
    local norm = clamp(surfaceIndex or 0.0, 0.0, 1.0)
    return math.floor(norm * (RH_MoistureMap.GRADIENT_STEPS - 1) + 0.5) + 1
end

local function classifySoilLevel(soilPct)
    local norm = clamp(((soilPct or 18.0) - 13.0) / 20.0, 0.0, 1.0)
    return math.floor(norm * (RH_MoistureMap.GRADIENT_STEPS - 1) + 0.5) + 1
end

local function levelToTier(level)
    local t = math.floor(((level - 1) / (RH_MoistureMap.GRADIENT_STEPS - 1)) * 4 + 0.5) + 1
    if t < 1 then
        return 1
    elseif t > 5 then
        return 5
    end
    return t
end

local function getElevDelta(self, h0)
    if (self._elevCount or 0) < 16 then
        return 0.0
    end
    local span = (self._maxFieldY or 0.0) - (self._minFieldY or 0.0)
    if span < 1.5 then
        return 0.0
    end
    local scale = math.max(4.5, span * 0.42)
    return clamp((self.meanFieldY - (h0 or 0.0)) / scale, -1.0, 1.0)
end

function RH_MoistureMap:getOrPopulateCoarseCell(moistureSys, cix, ciz, trackElev)
    local coarseSize = self.coarseSize
    local cIdx = ciz * coarseSize + cix + 1
    local relief = self.coarseRelief[cIdx]
    local northSlope, soilTex, h0

    if relief == nil then
        local halfSize = self.terrainSize * 0.5
        local coarseCellSize = self.coarseCellSize
        local coarseCx = -halfSize + (cix + 0.5) * coarseCellSize
        local coarseCz = -halfSize + (ciz + 0.5) * coarseCellSize
        local soilTypeIdx
        relief, northSlope, soilTypeIdx, h0 = moistureSys:computeTerrainReliefAndSoil(coarseCx, coarseCz)
        h0 = h0 or 0.0
        soilTex = RH_MoistureSystem.getSoilTypeOffsetPct(soilTypeIdx)

        self.coarseRelief[cIdx] = relief
        self.coarseNorthSlope[cIdx] = northSlope
        self.coarseSoilTex[cIdx] = soilTex
        self.coarseHeight[cIdx] = h0
    else
        northSlope = self.coarseNorthSlope[cIdx]
        soilTex = self.coarseSoilTex[cIdx] or 0.0
        h0 = self.coarseHeight[cIdx] or 0.0
    end

    if trackElev == true then
        self._elevSum = self._elevSum + h0
        self._elevCount = self._elevCount + 1
        if self._minFieldY == nil or h0 < self._minFieldY then
            self._minFieldY = h0
        end
        if self._maxFieldY == nil or h0 > self._maxFieldY then
            self._maxFieldY = h0
        end
    end

    return relief, northSlope, soilTex, h0
end

function RH_MoistureMap:sampleCoarseBilinear(moistureSys, wx, wz, trackElev)
    local coarseSize = self.coarseSize
    local halfSize = self.terrainSize * 0.5
    local fx = ((wx + halfSize) / self.terrainSize) * coarseSize - 0.5
    local fz = ((wz + halfSize) / self.terrainSize) * coarseSize - 0.5
    local x0 = clamp(math.floor(fx), 0, coarseSize - 1)
    local z0 = clamp(math.floor(fz), 0, coarseSize - 1)
    local x1 = math.min(coarseSize - 1, x0 + 1)
    local z1 = math.min(coarseSize - 1, z0 + 1)
    local tx = clamp(fx - x0, 0.0, 1.0)
    local tz = clamp(fz - z0, 0.0, 1.0)

    local r00, ns00, st00, h00 = self:getOrPopulateCoarseCell(moistureSys, x0, z0, trackElev)
    local r10, ns10, st10, h10 = self:getOrPopulateCoarseCell(moistureSys, x1, z0, false)
    local r01, ns01, st01, h01 = self:getOrPopulateCoarseCell(moistureSys, x0, z1, false)
    local r11, ns11, st11, h11 = self:getOrPopulateCoarseCell(moistureSys, x1, z1, false)

    local itx = 1.0 - tx
    local itz = 1.0 - tz
    local w00 = itx * itz
    local w10 = tx * itz
    local w01 = itx * tz
    local w11 = tx * tz

    local relief = r00 * w00 + r10 * w10 + r01 * w01 + r11 * w11
    local northSlope = ns00 * w00 + ns10 * w10 + ns01 * w01 + ns11 * w11
    local soilTex = st00 * w00 + st10 * w10 + st01 * w01 + st11 * w11
    local h0 = h00 * w00 + h10 * w10 + h01 * w01 + h11 * w11

    return relief, northSlope, soilTex, h0
end

function RH_MoistureMap:inspectWorldPos(wx, wz, layer)
    if not self.isInitialized or not self:isMoistureEnabled() then
        return false, nil, nil, nil
    end
    if type(wx) ~= "number" or type(wz) ~= "number" then
        return false, nil, nil, nil
    end

    local halfSize = self.terrainSize * 0.5
    if wx < -halfSize or wx > halfSize or wz < -halfSize or wz > halfSize then
        return false, nil, nil, nil
    end
    if not isFieldGroundAt(self, wx, wz) then
        return false, nil, nil, nil
    end

    local moistureSys = self:getMoistureSystem()
    if moistureSys == nil then
        return false, nil, nil, nil
    end

    local relief, northSlope, soilTex, h0 = self:sampleCoarseBilinear(moistureSys, wx, wz, false)
    local elevDelta = getElevDelta(self, h0)
    local spotNoise = moistureSys:sampleSpatialNoise(wx, wz)
    local surfaceIndex, soilPct = moistureSys:evaluateLandscapeMoisture(relief, northSlope, 0, spotNoise, elevDelta, soilTex)

    local microTag = RH_MoistureSystem.classifyMicroTag(relief, northSlope)
    if microTag == "flat" and ((self._maxFieldY or 0.0) - (self._minFieldY or 0.0)) >= 1.5 then
        if elevDelta >= 0.22 then
            microTag = "lowland"
        elseif elevDelta <= -0.22 then
            microTag = "hilltop"
        end
    end

    local isSoil = ((layer or self.activeLayer) == RH_MoistureMap.LAYER_SOIL)
    local level = isSoil and classifySoilLevel(soilPct) or classifySurfaceLevel(surfaceIndex)
    local tier = levelToTier(level)

    return true, microTag, tier, level
end

local function writeRowSpansToBitMap(modifier, filter, rowVals, gridSize, halfSize, cellSize, wz0, wz1)
    if modifier == nil then
        return
    end
    local spanStart = 0
    local spanVal = rowVals[1]

    for ix = 1, gridSize - 1 do
        local v = rowVals[ix + 1]
        if v ~= spanVal then
            if spanVal > 0 then
                local wx0 = -halfSize + spanStart * cellSize
                local wx1 = -halfSize + ix * cellSize
                modifier:setParallelogramWorldCoords(wx0, wz0, wx1, wz0, wx0, wz1, DensityCoordType.POINT_POINT_POINT)
                if filter ~= nil then
                    modifier:executeSet(spanVal, filter)
                else
                    modifier:executeSet(spanVal)
                end
            end
            spanStart = ix
            spanVal = v
        end
    end

    if spanVal > 0 then
        local wx0 = -halfSize + spanStart * cellSize
        local wx1 = halfSize
        modifier:setParallelogramWorldCoords(wx0, wz0, wx1, wz0, wx0, wz1, DensityCoordType.POINT_POINT_POINT)
        if filter ~= nil then
            modifier:executeSet(spanVal, filter)
        else
            modifier:executeSet(spanVal)
        end
    end
end

local function recordRowSpansRLE(iz, rowVals, gridSize, spanBuf, spanCount)
    local spanStart = 0
    local spanVal = rowVals[1]

    for ix = 1, gridSize - 1 do
        local v = rowVals[ix + 1]
        if v ~= spanVal then
            if spanVal > 0 then
                local base = spanCount * 4
                spanBuf[base + 1] = spanStart
                spanBuf[base + 2] = ix
                spanBuf[base + 3] = iz
                spanBuf[base + 4] = spanVal
                spanCount = spanCount + 1
            end
            spanStart = ix
            spanVal = v
        end
    end

    if spanVal > 0 then
        local base = spanCount * 4
        spanBuf[base + 1] = spanStart
        spanBuf[base + 2] = gridSize
        spanBuf[base + 3] = iz
        spanBuf[base + 4] = spanVal
        spanCount = spanCount + 1
    end

    return spanCount
end

function RH_MoistureMap:bakeRowChunk(iz, ixStart, ixEnd)
    local moistureSys = self:getMoistureSystem()
    if moistureSys == nil then
        return
    end

    local gridSize = self.gridSize
    local cellSize = self.cellSize
    local halfSize = self.terrainSize * 0.5
    local wzCenter = -halfSize + (iz + 0.5) * cellSize

    local cropRow = self._cropRow
    local soilRow = self._soilRow
    local cStart = ixStart or 0
    local cEnd = ixEnd or gridSize

    if self.useNativeOverlay then
        -- Clip static spatial anomaly with groundTypeFilter when safe (<= 4x ratio), otherwise strictly by cell center
        local halfCell = cellSize * 0.52
        local useFilter = (self.groundTypeFilter ~= nil)
        for ix = cStart, cEnd - 1 do
            local wxCenter = -halfSize + (ix + 0.5) * cellSize
            local onField = isFieldGroundAt(self, wxCenter, wzCenter)
            if onField then
                self._bakeCropCells = self._bakeCropCells + 1
                self._bakeSoilCells = self._bakeSoilCells + 1
            end

            local includeCell = onField
            if (not includeCell) and useFilter then
                includeCell = isFieldGroundAt(self, wxCenter - halfCell, wzCenter - halfCell)
                    or isFieldGroundAt(self, wxCenter + halfCell, wzCenter - halfCell)
                    or isFieldGroundAt(self, wxCenter - halfCell, wzCenter + halfCell)
                    or isFieldGroundAt(self, wxCenter + halfCell, wzCenter + halfCell)
            end

            if includeCell then
                local relief, northSlope, soilTex, h0 = self:sampleCoarseBilinear(moistureSys, wxCenter, wzCenter, false)
                local elevDelta = getElevDelta(self, h0)
                local spotNoise = moistureSys:sampleSpatialNoise(wxCenter, wzCenter)
                local staticSurf, staticSoil = RH_MoistureSystem.evaluateStaticLandscapeOffsets(
                    relief, northSlope, 0, spotNoise, elevDelta, soilTex
                )
                cropRow[ix + 1] = encodeStaticSurface(self, staticSurf)
                soilRow[ix + 1] = encodeStaticSoil(self, staticSoil)
            else
                cropRow[ix + 1] = 0
                soilRow[ix + 1] = 0
            end
        end

        if cEnd >= gridSize then
            local wz0 = -halfSize + iz * cellSize
            local wz1 = (iz + 1 < gridSize) and (-halfSize + (iz + 1) * cellSize) or halfSize
            writeRowSpansToBitMap(self.surfaceModifier, self.groundTypeFilter, cropRow, gridSize, halfSize, cellSize, wz0, wz1)
            writeRowSpansToBitMap(self.soilModifier, self.groundTypeFilter, soilRow, gridSize, halfSize, cellSize, wz0, wz1)
        end
    else
        for ix = cStart, cEnd - 1 do
            local wxCenter = -halfSize + (ix + 0.5) * cellSize
            if not isFieldGroundAt(self, wxCenter, wzCenter) then
                cropRow[ix + 1] = 0
                soilRow[ix + 1] = 0
            else
                self._bakeFieldCells = self._bakeFieldCells + 1

                local relief, northSlope, soilTex, h0 = self:sampleCoarseBilinear(moistureSys, wxCenter, wzCenter, true)
                local elevDelta = getElevDelta(self, h0)
                local spotNoise = moistureSys:sampleSpatialNoise(wxCenter, wzCenter)
                local staticSurf, staticSoil = RH_MoistureSystem.evaluateStaticLandscapeOffsets(
                    relief, northSlope, 0, spotNoise, elevDelta, soilTex
                )

                cropRow[ix + 1] = encodeStaticSurface(self, staticSurf)
                soilRow[ix + 1] = encodeStaticSoil(self, staticSoil)
                self._bakeCropCells = self._bakeCropCells + 1
                self._bakeSoilCells = self._bakeSoilCells + 1
            end
        end

        if cEnd >= gridSize then
            self._cropSpanCount = recordRowSpansRLE(iz, cropRow, gridSize, self._cropSpans, self._cropSpanCount)
            self._soilSpanCount = recordRowSpansRLE(iz, soilRow, gridSize, self._soilSpans, self._soilSpanCount)
        end
    end
end

function RH_MoistureMap:rebuildRlePalette(layer)
    local moistureSys = self:getMoistureSystem()
    if moistureSys == nil then
        return
    end
    local targetLayer = (layer == RH_MoistureMap.LAYER_SOIL) and RH_MoistureMap.LAYER_SOIL or RH_MoistureMap.LAYER_CROP
    local isSoil = (targetLayer == RH_MoistureMap.LAYER_SOIL)
    local anchors = isSoil and RH_MoistureMap.SOIL_COLORS or RH_MoistureMap.CROP_COLORS
    local staticVals = isSoil and self._staticSoilVals or self._staticSurfVals
    local lut = self._rlePalette

    for bin = 1, RH_MoistureMap.STATIC_BINS do
        local norm
        if isSoil then
            local _, soilPct = moistureSys:evaluateLandscapeFromStatic(0.0, staticVals[bin])
            norm = clamp((soilPct - 13.0) / 20.0, 0.0, 1.0)
        else
            local surfaceIndex, _ = moistureSys:evaluateLandscapeFromStatic(staticVals[bin], 0.0)
            norm = clamp(surfaceIndex, 0.0, 1.0)
        end
        local r, g, b = sampleAnchorColor(anchors, norm)
        local entry = lut[bin]
        if entry == nil then
            lut[bin] = { r, g, b }
        else
            entry[1] = r
            entry[2] = g
            entry[3] = b
        end
    end
    self._rlePaletteLayer = targetLayer
end

function RH_MoistureMap:rebuildVisOverlay(layer)
    if not self.useNativeOverlay or self.visOverlay == nil then
        return
    end
    local moistureSys = self:getMoistureSystem()
    if moistureSys == nil then
        return
    end
    local targetLayer = (layer == RH_MoistureMap.LAYER_SOIL) and RH_MoistureMap.LAYER_SOIL or RH_MoistureMap.LAYER_CROP
    local isSoil = (targetLayer == RH_MoistureMap.LAYER_SOIL)
    local targetMap = isSoil and self.soilBitMap or self.surfaceBitMap
    if targetMap == nil then
        return
    end

    local anchors = isSoil and RH_MoistureMap.SOIL_COLORS or RH_MoistureMap.CROP_COLORS
    local staticVals = isSoil and self._staticSoilVals or self._staticSurfVals

    resetDensityMapVisualizationOverlay(self.visOverlay)
    for bin = 1, RH_MoistureMap.STATIC_BINS do
        local norm
        if isSoil then
            local _, soilPct = moistureSys:evaluateLandscapeFromStatic(0.0, staticVals[bin])
            norm = clamp((soilPct - 13.0) / 20.0, 0.0, 1.0)
        else
            local surfaceIndex, _ = moistureSys:evaluateLandscapeFromStatic(staticVals[bin], 0.0)
            norm = clamp(surfaceIndex, 0.0, 1.0)
        end
        local r, g, b = sampleAnchorColor(anchors, norm)
        setDensityMapVisualizationOverlayStateColor(
            self.visOverlay, targetMap, 0, 0,
            0, RH_MoistureMap.STATIC_BITS, bin, r, g, b
        )
    end

    generateDensityMapVisualizationOverlay(self.visOverlay)
    self._visGenerating = true
    self._visLayer = targetLayer
    self.lastBakeTimeMs = g_time or 0
    self.lastBakedStraw = moistureSys.strawWetness or 0.0
    self.lastBakedGrain = moistureSys.cropRainRetention or 0.0
    self.lastBakedSoil = moistureSys.soilWetness or 0.0
    self._bgMoistureDirty = false
    self._lutRecolorCount = (self._lutRecolorCount or 0) + 1

    if getIsDensityMapVisualizationOverlayReady(self.visOverlay) then
        self._visGenerating = false
        self._visReady = true
    end
end

function RH_MoistureMap:recolorForWeather(layer)
    local targetLayer = (layer == RH_MoistureMap.LAYER_SOIL) and RH_MoistureMap.LAYER_SOIL or RH_MoistureMap.LAYER_CROP
    if self.useNativeOverlay then
        self:rebuildVisOverlay(targetLayer)
    else
        self:rebuildRlePalette(targetLayer)
        local moistureSys = self:getMoistureSystem()
        self.lastBakeTimeMs = g_time or 0
        self.lastBakedStraw = moistureSys and moistureSys.strawWetness or 0.0
        self.lastBakedGrain = moistureSys and moistureSys.cropRainRetention or 0.0
        self.lastBakedSoil = moistureSys and moistureSys.soilWetness or 0.0
        self._bgMoistureDirty = false
        self._lutRecolorCount = (self._lutRecolorCount or 0) + 1
    end
end

function RH_MoistureMap:precomputeCoarseGrid(moistureSys)
    if self._coarseBakedOnce or self.terrainNode == nil or getTerrainHeightAtWorldPos == nil then
        return
    end
    self._elevSum = 0.0
    self._elevCount = 0
    self._minFieldY = nil
    self._maxFieldY = nil

    local coarseSize = self.coarseSize or 128
    local coarseCellSize = self.coarseCellSize or (self.terrainSize / coarseSize)
    local halfSize = self.terrainSize * 0.5
    local terrainNode = self.terrainNode
    local heights = self.coarseHeight
    local soilTexArr = self.coarseSoilTex
    local reliefArr = self.coarseRelief
    local slopeArr = self.coarseNorthSlope
    local hasSoilMap = (RH_MoistureSystem ~= nil and RH_MoistureSystem.hasExternalSoilMap ~= nil and RH_MoistureSystem.hasExternalSoilMap()) == true

    -- Pass A: Sample terrain height once per coarse cell + field elevation baseline + external soil index
    for ciz = 0, coarseSize - 1 do
        local cz = -halfSize + (ciz + 0.5) * coarseCellSize
        local rowOff = ciz * coarseSize
        for cix = 0, coarseSize - 1 do
            local cx = -halfSize + (cix + 0.5) * coarseCellSize
            local idx = rowOff + cix + 1
            local h0 = getTerrainHeightAtWorldPos(terrainNode, cx, 0, cz) or 0.0
            heights[idx] = h0

            if isFieldGroundAt(self, cx, cz) then
                self._elevSum = self._elevSum + h0
                self._elevCount = self._elevCount + 1
                if self._minFieldY == nil or h0 < self._minFieldY then
                    self._minFieldY = h0
                end
                if self._maxFieldY == nil or h0 > self._maxFieldY then
                    self._maxFieldY = h0
                end
            end

            if hasSoilMap then
                local stIdx = RH_MoistureSystem.queryExternalSoilTypeIndex(cx, cz)
                soilTexArr[idx] = RH_MoistureSystem.getSoilTypeOffsetPct(stIdx)
            else
                soilTexArr[idx] = 0.0
            end
        end
    end

    if self._elevCount >= 16 then
        self.meanFieldY = self._elevSum / self._elevCount
    else
        self.meanFieldY = 0.0
    end

    -- Precompute integer cell offsets for the 3 relief rings x 8 compass directions
    local maxIdx = coarseSize - 1
    local ringOffsets = {}
    local weightSum = 0.0
    for rIdx = 1, #COARSE_RELIEF_RINGS do
        local ring = COARSE_RELIEF_RINGS[rIdx]
        local radCells = math.max(1, math.floor(ring[1] / coarseCellSize + 0.5))
        local dirs = {}
        for dIdx = 1, 8 do
            local dir = COARSE_RING_DIRS[dIdx]
            dirs[dIdx] = {
                math.floor(radCells * dir[1] + 0.5),
                math.floor(radCells * dir[2] + 0.5),
            }
        end
        ringOffsets[rIdx] = { dirs, ring[2] }
        weightSum = weightSum + ring[2]
    end
    local invWeightSum = (weightSum > 0.0) and (1.0 / weightSum) or 0.0

    -- Pass B: Derive relief & north-facing slope purely in Lua memory (0 C++ queries)
    for ciz = 0, maxIdx do
        local rowOff = ciz * coarseSize
        local izN = (ciz > 0) and (ciz - 1) or 0
        local izS = (ciz < maxIdx) and (ciz + 1) or maxIdx
        local rowN = izN * coarseSize
        local rowS = izS * coarseSize
        local distZ = (izS - izN) * coarseCellSize
        local slopeScale = (distZ > 0.0) and (12.5 / distZ) or 0.0

        for cix = 0, maxIdx do
            local idx = rowOff + cix + 1
            local h0 = heights[idx]
            local relSum = 0.0
            for rIdx = 1, #ringOffsets do
                local rEntry = ringOffsets[rIdx]
                local dirs = rEntry[1]
                local sumH = 0.0
                for dIdx = 1, 8 do
                    local d = dirs[dIdx]
                    local nx = cix + d[1]
                    local nz = ciz + d[2]
                    if nx < 0 then nx = 0 elseif nx > maxIdx then nx = maxIdx end
                    if nz < 0 then nz = 0 elseif nz > maxIdx then nz = maxIdx end
                    sumH = sumH + heights[nz * coarseSize + nx + 1]
                end
                relSum = relSum + (h0 - sumH * 0.125) * rEntry[2]
            end
            reliefArr[idx] = relSum * invWeightSum
            slopeArr[idx] = clamp((heights[rowS + cix + 1] - heights[rowN + cix + 1]) * slopeScale, -1.0, 1.0)
        end
    end

    self._elevBakedOnce = true
    self._coarseBakedOnce = true
    self._coarseSoilMapPresent = hasSoilMap
    self._bakeFieldCells = self._elevCount

    -- Pass C: Compute adaptive per-map [min, max] static offset bounds for full 8-bit (255-shade) precision
    local useFieldFilter = (self._elevCount >= 16)
    local minS, maxS = nil, nil
    local minL, maxL = nil, nil
    for ciz = 0, maxIdx do
        local cz = -halfSize + (ciz + 0.5) * coarseCellSize
        local rowOff = ciz * coarseSize
        for cix = 0, maxIdx do
            local cx = -halfSize + (cix + 0.5) * coarseCellSize
            if (not useFieldFilter) or isFieldGroundAt(self, cx, cz) then
                local idx = rowOff + cix + 1
                local elevDelta = getElevDelta(self, heights[idx])
                local sOff, lOff = RH_MoistureSystem.evaluateStaticLandscapeOffsets(
                    reliefArr[idx], slopeArr[idx], 0, 0.0, elevDelta, soilTexArr[idx]
                )
                if minS == nil or sOff < minS then minS = sOff end
                if maxS == nil or sOff > maxS then maxS = sOff end
                if minL == nil or lOff < minL then minL = lOff end
                if maxL == nil or lOff > maxL then maxL = lOff end
            end
        end
    end

    if minS ~= nil and maxS ~= nil then
        local sLo = clamp(minS - 0.16, STATIC_SURF_MIN, STATIC_SURF_MAX)
        local sHi = clamp(maxS + 0.16, STATIC_SURF_MIN, STATIC_SURF_MAX)
        if (sHi - sLo) < 0.32 then
            local mid = (sLo + sHi) * 0.5
            sLo = clamp(mid - 0.16, STATIC_SURF_MIN, STATIC_SURF_MAX - 0.32)
            sHi = sLo + 0.32
        end
        self._staticSurfMin = sLo
        self._staticSurfSpan = sHi - sLo
    end
    if minL ~= nil and maxL ~= nil then
        local lLo = clamp(minL - 2.5, STATIC_SOIL_MIN, STATIC_SOIL_MAX)
        local lHi = clamp(maxL + 2.5, STATIC_SOIL_MIN, STATIC_SOIL_MAX)
        if (lHi - lLo) < 5.0 then
            local mid = (lLo + lHi) * 0.5
            lLo = clamp(mid - 2.5, STATIC_SOIL_MIN, STATIC_SOIL_MAX - 5.0)
            lHi = lLo + 5.0
        end
        self._staticSoilMin = lLo
        self._staticSoilSpan = lHi - lLo
    end
    self:rebuildStaticBinTables()
end

function RH_MoistureMap:startBake()
    if not self:ensureInitialized() then
        return
    end
    self:precomputeCoarseGrid(self:getMoistureSystem())
    self.isBaking = true
    self.bakeRow = 0
    self.bakeCol = 0
    self._bgMoistureDirty = false
    self._bakeFieldCells = self._elevCount or 0
    self._bakeCropCells = 0
    self._bakeSoilCells = 0
    self._cropSpanCount = 0
    self._soilSpanCount = 0

    if self.useNativeOverlay then
        local halfSize = self.terrainSize * 0.5
        if self.surfaceModifier ~= nil then
            self.surfaceModifier:setParallelogramWorldCoords(-halfSize, -halfSize, halfSize, -halfSize, -halfSize, halfSize, DensityCoordType.POINT_POINT_POINT)
            self.surfaceModifier:executeSet(0)
        end
        if self.soilModifier ~= nil then
            self.soilModifier:setParallelogramWorldCoords(-halfSize, -halfSize, halfSize, -halfSize, -halfSize, halfSize, DensityCoordType.POINT_POINT_POINT)
            self.soilModifier:executeSet(0)
        end
    end
end

function RH_MoistureMap:ensureUpToDate(layer, forceRebuild)
    local targetLayer = layer or RH_MoistureMap.LAYER_CROP
    if targetLayer ~= RH_MoistureMap.LAYER_CROP and targetLayer ~= RH_MoistureMap.LAYER_SOIL and targetLayer ~= RH_MoistureMap.LAYER_FIELDS then
        targetLayer = RH_MoistureMap.LAYER_CROP
    end
    self.activeLayer = targetLayer

    if targetLayer == RH_MoistureMap.LAYER_FIELDS then
        if not self:ensureInitialized() then
            return
        end
        local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
        if scanner ~= nil then
            scanner:ensureClientFarmOverview(resolveActiveFarmId(), forceRebuild == true)
            if scanner:hasClientScan() and not (scanner.isClientScanning and scanner:isClientScanning())
                and self._fieldsPass1Job == nil and self._fieldsBorderJob == nil and not self._fieldsVisGenerating
                and (forceRebuild == true or self._fieldsBakedVersion ~= scanner.clientScanVersion) then
                self:bakeFieldsFromScanner(scanner)
            end
        end
        return
    end

    if not self:isMoistureEnabled() then
        return
    end
    if not self:ensureInitialized() then
        return
    end

    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner ~= nil and scanner.ensureClientFarmOverview ~= nil then
        scanner:ensureClientFarmOverview(resolveActiveFarmId(), false)
    end

    local sys = self:getMoistureSystem()
    local straw = sys and sys.strawWetness or 0.0
    local grain = sys and sys.cropRainRetention or 0.0
    local soil = sys and sys.soilWetness or 0.0
    local curTime = g_time or 0

    local stale = (not self.hasBakedOnce)
        or (self._bgMoistureDirty == true)
        or (math.abs(straw - self.lastBakedStraw) >= 0.03)
        or (math.abs(grain - self.lastBakedGrain) >= 0.025)
        or (math.abs(soil - self.lastBakedSoil) >= 0.02)
        or ((curTime - (self.lastBakeTimeMs or -1)) >= AUTO_REFRESH_MS)

    if (not self.hasBakedOnce) or (forceRebuild == true) then
        if forceRebuild == true and RH_MoistureSystem ~= nil and RH_MoistureSystem.hasExternalSoilMap ~= nil
            and RH_MoistureSystem.hasExternalSoilMap() ~= self._coarseSoilMapPresent then
            self._coarseBakedOnce = false
            self._elevBakedOnce = false
        end
        if not self.isBaking or forceRebuild == true then
            self:startBake()
        end
    elseif stale
        or (self.useNativeOverlay and self._visLayer ~= targetLayer)
        or ((not self.useNativeOverlay) and self._rlePaletteLayer ~= targetLayer) then
        self:recolorForWeather(targetLayer)
    end
end

function RH_MoistureMap:update(dt)
    if g_dedicatedServer ~= nil or g_currentMission == nil or not g_currentMission:getIsClient() then
        return
    end

    local nowMs = g_time or 0
    if self._lastUpdateTimeMs == nowMs then
        return
    end
    self._lastUpdateTimeMs = nowMs

    local diag = RH_DiagnosticTool
    local t0 = (diag and diag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil
    self:_updateStep(dt, nowMs)
    if t0 ~= nil then
        diag.perfSample("moistureMap", (getTimeSec() - t0) * 1000.0)
    end
end

function RH_MoistureMap:_updateStep(dt, nowMs)

    if not self.isMenuOpen then
        local stepDt = math.min(dt or 16, 100)
        local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner

        if not self._prewarmDone then
            if self._prewarmStage == 0 then
                self._prewarmTimerMs = (self._prewarmTimerMs or 0) + stepDt
                if self._prewarmTimerMs >= PREWARM_DELAY_MS then
                    if self:ensureInitialized() then
                        if scanner ~= nil and scanner.ensureClientFarmOverview then
                            scanner:ensureClientFarmOverview(resolveActiveFarmId(), false)
                        end
                        self._prewarmStage = 1
                    end
                end
            elseif self._prewarmStage == 1 then
                local scannerBusy = (scanner ~= nil and scanner.isClientScanning and scanner:isClientScanning()) or false
                if not scannerBusy and self._fieldsPass1Job == nil and self._fieldsBorderJob == nil and not self._fieldsVisGenerating then
                    if scanner ~= nil and scanner.hasClientScan and scanner:hasClientScan()
                        and self._fieldsBakedVersion ~= (scanner.clientScanVersion or 0) then
                        self:bakeFieldsFromScanner(scanner)
                    else
                        self._prewarmStage = 2
                    end
                end
            elseif self._prewarmStage == 2 then
                if self:isMoistureEnabled() and not self.hasBakedOnce and not self.isBaking then
                    self:startBake()
                end
                self._prewarmDone = true
            end
        elseif self.isInitialized and not self.isBaking and self._fieldsPass1Job == nil and self._fieldsBorderJob == nil and not self._fieldsVisGenerating and not self._visGenerating then
            -- Event-driven background field rescan (after day/period change, farmland purchase/sale, or farm switch)
            if scanner ~= nil and scanner._bgRefreshPending then
                local delay = (scanner._bgRefreshDelayMs or 0) - stepDt
                scanner._bgRefreshDelayMs = delay
                local activeFarm = resolveActiveFarmId()
                local farmChanged = (activeFarm ~= (scanner.clientFarmId or -1))
                local immediate = (scanner._bgRefreshImmediate == true)
                if delay <= 0 and (farmChanged or immediate or (nowMs - (self._lastBgFieldRefreshMs or 0)) >= BG_FIELD_MIN_INTERVAL_MS) then
                    local scannerBusy = (scanner.isClientScanning and scanner:isClientScanning()) == true
                    local checkContractSigOnly = (scanner._bgRefreshIfContractChanged == true)
                    local shouldRun = (activeFarm > 0)
                    if shouldRun and checkContractSigOnly and not farmChanged and scanner.clientSummary ~= nil then
                        local curSig = RH_FieldScanner.getActiveContractSignature(activeFarm)
                        if curSig == (scanner._lastClientContractSig or "") then
                            shouldRun = false
                        end
                    end
                    if not shouldRun then
                        scanner._bgRefreshPending = false
                        scanner._bgRefreshImmediate = false
                        scanner._bgRefreshIfContractChanged = false
                    elseif immediate or (not scannerBusy) then
                        -- Immediate contract/farm changes restart even a stale in-flight scan so no field is dropped.
                        scanner._bgRefreshPending = false
                        scanner._bgRefreshImmediate = false
                        scanner._bgRefreshIfContractChanged = false
                        self._lastBgFieldRefreshMs = nowMs
                        if scanner.ensureClientFarmOverview then
                            scanner:ensureClientFarmOverview(activeFarm, true)
                        end
                    end
                    -- Non-immediate refresh while busy stays pending until the active scan finishes.
                end
            end
        end
    end

    if not self.isInitialized then
        return
    end

    if self.useNativeOverlay and self._visGenerating and self.visOverlay ~= nil then
        if getIsDensityMapVisualizationOverlayReady(self.visOverlay) then
            self._visGenerating = false
            self._visReady = true
        end
    end

    if self.isMenuOpen and self.hasBakedOnce and self.activeLayer ~= RH_MoistureMap.LAYER_FIELDS
        and self:isMoistureEnabled() and not self.isBaking and not self._visGenerating then
        if (nowMs - (self.lastBakeTimeMs or 0)) >= 500 then
            local sys = self:getMoistureSystem()
            local straw = sys and sys.strawWetness or 0.0
            local grain = sys and sys.cropRainRetention or 0.0
            local soil = sys and sys.soilWetness or 0.0
            if self._bgMoistureDirty == true
                or math.abs(straw - self.lastBakedStraw) >= 0.01
                or math.abs(grain - self.lastBakedGrain) >= 0.01
                or math.abs(soil - self.lastBakedSoil) >= 0.01 then
                self:recolorForWeather(self.activeLayer)
            end
        end
    end

    if self.useNativeOverlay and self._fieldsVisGenerating and self.fieldsFillVisOverlay ~= nil and self.fieldsBorderVisOverlay ~= nil then
        if getIsDensityMapVisualizationOverlayReady(self.fieldsFillVisOverlay)
            and getIsDensityMapVisualizationOverlayReady(self.fieldsBorderVisOverlay) then
            self._fieldsVisGenerating = false
            self._fieldsVisReady = true
        end
    end

    if self._fieldsPass1Job ~= nil then
        self:stepFieldsPass1Bake()
    elseif self.activeLayer == RH_MoistureMap.LAYER_FIELDS and not self._fieldsVisGenerating then
        local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
        if scanner ~= nil and not (scanner.isClientScanning and scanner:isClientScanning())
            and scanner:hasClientScan() and self._fieldsBakedVersion ~= scanner.clientScanVersion then
            self:bakeFieldsFromScanner(scanner)
        end
    end

    if not self.isBaking then
        return
    end

    local tStart = nowSec()
    local bakeBudget = self.isMenuOpen and BAKE_BUDGET_SEC or BG_BAKE_BUDGET_SEC
    local chunkCols = self.isMenuOpen and 192 or 96
    while self.bakeRow < self.gridSize do
        local ixStart = self.bakeCol or 0
        local ixEnd = math.min(self.gridSize, ixStart + chunkCols)
        self:bakeRowChunk(self.bakeRow, ixStart, ixEnd)
        if ixEnd >= self.gridSize then
            self.bakeCol = 0
            self.bakeRow = self.bakeRow + 1
        else
            self.bakeCol = ixEnd
        end
        if (nowSec() - tStart) >= bakeBudget then
            break
        end
    end

    if self.bakeRow >= self.gridSize then
        self:finishBake()
    end
end

function RH_MoistureMap:finishBake()
    if self._elevCount >= 16 and not self._elevBakedOnce then
        self.meanFieldY = self._elevSum / self._elevCount
    end
    self._elevBakedOnce = true

    self.isBaking = false
    self.hasBakedOnce = true
    self.lastBakeTimeMs = g_time or 0
    local sys = self:getMoistureSystem()
    self.lastBakedStraw = sys and sys.strawWetness or 0.0
    self.lastBakedGrain = sys and sys.cropRainRetention or 0.0
    self.lastBakedSoil = sys and sys.soilWetness or 0.0

    local targetLayer = (self.activeLayer == RH_MoistureMap.LAYER_SOIL) and RH_MoistureMap.LAYER_SOIL or RH_MoistureMap.LAYER_CROP
    if self.useNativeOverlay then
        self:rebuildVisOverlay(targetLayer)
    else
        self:rebuildRlePalette(targetLayer)
    end

    local msg = string.format(
        "RH [MoistureMap]: Baked %dx%d (%s bit=%d vis=%d surfSpan=%.2f soilSpan=%.1f) terrain=%.0f meanY=%.1f coarseFields=%d surfSpans=%d soilSpans=%d",
        self.gridSize, self.gridSize,
        self.useNativeOverlay and "nativeGPU-LUT" or "RLE-LUT",
        self.useNativeOverlay and (self.bitMapResolution or 0) or self.gridSize,
        self.useNativeOverlay and self.visResolution or self.gridSize,
        self._staticSurfSpan or 0.0,
        self._staticSoilSpan or 0.0,
        self.terrainSize, self.meanFieldY or 0.0, self._bakeFieldCells, self._cropSpanCount, self._soilSpanCount
    )
    if not self._loggedFirstBake and Logging and Logging.info then
        self._loggedFirstBake = true
        Logging.info(msg)
    elseif rh_log then
        rh_log(msg)
    end
end

function RH_MoistureMap:prewarmOnMissionLoad()
    if g_dedicatedServer ~= nil or g_currentMission == nil or not g_currentMission:getIsClient() then
        return
    end
    if not self:ensureInitialized() then
        return
    end

    local t0 = nowSec()
    local moisturePrewarmed = false
    if self:isMoistureEnabled() and not self.hasBakedOnce then
        self:startBake()
        for iz = 0, self.gridSize - 1 do
            self:bakeRowChunk(iz, 0, self.gridSize)
        end
        self.bakeRow = self.gridSize
        self.bakeCol = 0
        self:finishBake()
        moisturePrewarmed = true
    end

    self._prewarmStage = 2
    self._prewarmDone = true
    if g_server == nil then
        -- Force an immediate rebake once the server sends the authoritative initial moisture sync
        self._awaitingInitialClientSync = true
    end

    local elapsed = math.max(0.0, nowSec() - t0)
    if Logging and Logging.info then
        Logging.info(string.format(
            "RH [MoistureMap]: Load-screen moisture prewarm finished in %.2fs (moisture=%s)",
            elapsed, tostring(moisturePrewarmed)
        ))
    end
end

function RH_MoistureMap:onCurrentMissionLoaded()
    self:prewarmFieldsSync("missionLoaded")
end

function RH_MoistureMap:onCurrentMissionStart()
    self:prewarmFieldsSync("missionStart")
end

function RH_MoistureMap:drawOverlay(ingameMap)
    if ingameMap == nil or ingameMap.fullScreenLayout == nil then
        return
    end

    local isFieldsLayer = (self.activeLayer == RH_MoistureMap.LAYER_FIELDS)
    if (not isFieldsLayer) and (not self:isMoistureEnabled()) then
        return
    end

    local layout = ingameMap.fullScreenLayout
    local mapW, mapH = layout:getMapSize()
    local mapX, mapY = layout:getMapPosition()
    local extOffX = ingameMap.mapExtensionOffsetX or 0.25
    local extOffZ = ingameMap.mapExtensionOffsetZ or 0.25
    local extScale = ingameMap.mapExtensionScaleFactor or 0.5

    local playX = mapX + mapW * extOffX
    local playY = mapY + mapH * extOffZ
    local playW = mapW * extScale
    local playH = mapH * extScale

    self._lastDrawCalls = self._lastDrawCalls + 1
    self._lastMapX = playX
    self._lastMapY = playY
    self._lastMapW = playW
    self._lastMapH = playH

    if isFieldsLayer then
        if self.useNativeOverlay then
            if self._fieldsVisReady and renderOverlay ~= nil and setOverlayColor ~= nil then
                if self.fieldsFillVisOverlay ~= nil then
                    setOverlayColor(self.fieldsFillVisOverlay, 1, 1, 1, 0.22)
                    renderOverlay(self.fieldsFillVisOverlay, playX, playY, playW, playH)
                end
                if self.fieldsBorderVisOverlay ~= nil then
                    setOverlayColor(self.fieldsBorderVisOverlay, 1, 1, 1, 0.96)
                    renderOverlay(self.fieldsBorderVisOverlay, playX, playY, playW, playH)
                end
            end
            return
        end

        local overlayId = self.spanOverlayId
        if overlayId == nil or overlayId == 0 or renderOverlay == nil or setOverlayColor == nil or (self._fieldsSpanCount or 0) <= 0 then
            return
        end
        local spanBuf = self._fieldsSpans
        local invGrid = 1.0 / (self._fieldsScanGridDim or self.gridSize)
        local halfPadX = (g_pixelSizeX or 0.00052) * 0.70
        local halfPadY = (g_pixelSizeY or 0.00093) * 0.70
        local lastVal = -1
        local count4 = self._fieldsSpanCount * 4
        for base = 0, count4 - 1, 4 do
            local ix0 = spanBuf[base + 1]
            local ix1 = spanBuf[base + 2]
            local iz = spanBuf[base + 3]
            local stateVal = spanBuf[base + 4]
            local sx = playX + (ix0 * invGrid) * playW - halfPadX
            local sx2 = playX + (ix1 * invGrid) * playW + halfPadX
            local sy = playY + (1.0 - (iz + 1) * invGrid) * playH - halfPadY
            local sy2 = playY + (1.0 - iz * invGrid) * playH + halfPadY
            if sx2 > 0.0 and sx < 1.0 and sy2 > 0.0 and sy < 1.0 then
                local rx = (sx < 0.0) and 0.0 or sx
                local ry = (sy < 0.0) and 0.0 or sy
                local rx2 = (sx2 > 1.0) and 1.0 or sx2
                local ry2 = (sy2 > 1.0) and 1.0 or sy2
                if rx2 > rx and ry2 > ry then
                    if stateVal ~= lastVal then
                        local isBorder = stateVal > 4
                        local cat = isBorder and (stateVal - 4) or stateVal
                        local col = isBorder and (RH_MoistureMap.FIELD_BORDER_COLORS[cat] or RH_MoistureMap.FIELD_COLORS[cat]) or RH_MoistureMap.FIELD_COLORS[cat]
                        col = col or RH_MoistureMap.FIELD_COLORS[1]
                        setOverlayColor(overlayId, col[1], col[2], col[3], isBorder and 0.96 or 0.22)
                        lastVal = stateVal
                    end
                    renderOverlay(overlayId, rx, ry, rx2 - rx, ry2 - ry)
                end
            end
        end
        return
    end

    if self.useNativeOverlay then
        if self._visReady and self.visOverlay ~= nil and renderOverlay ~= nil and setOverlayColor ~= nil then
            setOverlayColor(self.visOverlay, 1, 1, 1, OVERLAY_ALPHA)
            renderOverlay(self.visOverlay, playX, playY, playW, playH)
        end
        return
    end

    local overlayId = self.spanOverlayId
    if overlayId == nil or overlayId == 0 or renderOverlay == nil or setOverlayColor == nil then
        return
    end

    local isSoil = (self.activeLayer == RH_MoistureMap.LAYER_SOIL)
    local spanCount = isSoil and self._soilSpanCount or self._cropSpanCount
    if spanCount <= 0 then
        return
    end

    local targetLayer = isSoil and RH_MoistureMap.LAYER_SOIL or RH_MoistureMap.LAYER_CROP
    if self._rlePaletteLayer ~= targetLayer or self._rlePalette[1] == nil then
        self:rebuildRlePalette(targetLayer)
    end

    local spanBuf = isSoil and self._soilSpans or self._cropSpans
    local fallbackPalette = isSoil and RH_MoistureMap.SOIL_GRADIENT or RH_MoistureMap.CROP_GRADIENT
    local livePalette = self._rlePalette
    local invGrid = 1.0 / self.gridSize
    local halfPadX = (g_pixelSizeX or 0.00052) * 0.70
    local halfPadY = (g_pixelSizeY or 0.00093) * 0.70

    local lastBin = -1
    local count4 = spanCount * 4
    for base = 0, count4 - 1, 4 do
        local ix0 = spanBuf[base + 1]
        local ix1 = spanBuf[base + 2]
        local iz = spanBuf[base + 3]
        local bin = spanBuf[base + 4]

        local sx = playX + (ix0 * invGrid) * playW - halfPadX
        local sx2 = playX + (ix1 * invGrid) * playW + halfPadX
        local sy = playY + (1.0 - (iz + 1) * invGrid) * playH - halfPadY
        local sy2 = playY + (1.0 - iz * invGrid) * playH + halfPadY

        if sx2 > 0.0 and sx < 1.0 and sy2 > 0.0 and sy < 1.0 then
            local rx = (sx < 0.0) and 0.0 or sx
            local ry = (sy < 0.0) and 0.0 or sy
            local rx2 = (sx2 > 1.0) and 1.0 or sx2
            local ry2 = (sy2 > 1.0) and 1.0 or sy2
            if rx2 > rx and ry2 > ry then
                if bin ~= lastBin then
                    local col = livePalette[bin] or fallbackPalette[1]
                    setOverlayColor(overlayId, col[1], col[2], col[3], OVERLAY_ALPHA)
                    lastBin = bin
                end
                renderOverlay(overlayId, rx, ry, rx2 - rx, ry2 - ry)
            end
        end
    end
end

function RH_MoistureMap:consoleCommandMapMode(modeArg)
    local cmd = (modeArg ~= nil) and string.lower(tostring(modeArg)) or ""
    local recolorMs = -1
    if cmd == "rebuild" then
        self._coarseBakedOnce = false
        self._elevBakedOnce = false
        self.coarseRelief = {}
        self.coarseNorthSlope = {}
        self.coarseSoilTex = {}
        self.coarseHeight = {}
        self:ensureUpToDate(self.activeLayer, true)
    elseif cmd == "recolor" then
        local t0 = nowSec()
        self:recolorForWeather(self.activeLayer)
        recolorMs = (nowSec() - t0) * 1000.0
    end

    local base = string.format(
        "RH [MoistureMap] init=%s native=%s visReady=%s baking=%s bitRes=%d grid=%d vis=%d recolors=%d meanY=%.1f span=%.1f fields=%d draws=%d rect=(%.3f,%.3f,%.3f,%.3f)",
        tostring(self.isInitialized),
        tostring(self.useNativeOverlay),
        tostring(self._visReady),
        tostring(self.isBaking),
        self.bitMapResolution or 0,
        self.gridSize or 0,
        self.visResolution or 0,
        self._lutRecolorCount or 0,
        self.meanFieldY or 0.0,
        (self._maxFieldY or 0.0) - (self._minFieldY or 0.0),
        self._bakeFieldCells or 0,
        self._lastDrawCalls or 0,
        self._lastMapX or 0,
        self._lastMapY or 0,
        self._lastMapW or 0,
        self._lastMapH or 0
    )
    if recolorMs >= 0 then
        return string.format("%s recolorMs=%.2f", base, recolorMs)
    end
    return base
end
