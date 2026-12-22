-- ============================================================================
-- RHM_MoistureMap.lua
-- Realistic Harvesting Mod - Informative 2-Layer Moisture Heatmap Engine (FS25)
-- ============================================================================
-- EN: Builds a native GPU 2048x2048 DensityMapVisualizationOverlay backed by
--     5-bit BitVectorMaps clipped in C++ at full FieldDensityMap.GROUND_TYPE
--     resolution (zero diagonal stair-steps), with a lightweight RLE span
--     fallback, adaptive hill/valley contrast, and a zero-allocation world
--     cursor inspector for qualitative microclimate & moisture zone readouts.
-- UA: Будує нативний GPU-оверлей 2048x2048 (BitVectorMap + DensityMapVisualizationOverlay)
--     із точною C++ обрізкою по пікселях орного ґрунту (FieldDensityMap.GROUND_TYPE),
--     адаптивним контрастом пагорбів/низин та інспектором мікроклімату під курсором.
-- ============================================================================

RHM_MoistureMap = {}
local RHM_MoistureMap_mt = Class(RHM_MoistureMap)

RHM_MoistureMap.LAYER_CROP = 1
RHM_MoistureMap.LAYER_SURFACE = 1
RHM_MoistureMap.LAYER_SOIL = 2
RHM_MoistureMap.LAYER_FIELDS = 3
RHM_MoistureMap.LAYER_COUNT = 3

-- 31 quantized gradient steps (values 1..31 stored in 5-bit BitVectorMap; 0 = transparent non-field)
RHM_MoistureMap.GRADIENT_STEPS = 31

-- 5 rich FS25 linear-space landscape surface wetness anchors
RHM_MoistureMap.CROP_COLORS = {
    [1] = { 0.07, 0.44, 0.12 }, -- Dry / Favorable
    [2] = { 0.34, 0.58, 0.05 }, -- Moderate
    [3] = { 0.82, 0.62, 0.03 }, -- Damp / Dew
    [4] = { 0.84, 0.26, 0.02 }, -- Wet
    [5] = { 0.68, 0.05, 0.04 }, -- Saturated
}

-- 4 FS25 linear-space field category anchors for Layer 3 ("My Fields")
RHM_MoistureMap.FIELD_COLORS = {
    [1] = { 0.34, 0.72, 0.06 }, -- Single Owned Field (lime green)
    [2] = { 0.04, 0.72, 0.66 }, -- Merged / Expanded Field (vivid teal/cyan)
    [3] = { 0.88, 0.50, 0.03 }, -- Custom Plowed Field (amber)
    [4] = { 0.10, 0.46, 0.92 }, -- Active Contract Field (blue)
}

RHM_MoistureMap.FIELD_BORDER_COLORS = {
    [1] = { 0.45, 0.88, 0.08 }, -- Crisp border lime
    [2] = { 0.08, 0.90, 0.82 }, -- Crisp border teal
    [3] = { 0.98, 0.62, 0.06 }, -- Crisp border amber
    [4] = { 0.22, 0.60, 0.98 }, -- Crisp border blue
}
-- 5 rich FS25 linear-space soil hydrology anchors
RHM_MoistureMap.SOIL_COLORS = {
    [1] = { 0.68, 0.50, 0.12 }, -- Dry Soil
    [2] = { 0.14, 0.52, 0.16 }, -- Optimal Soil
    [3] = { 0.04, 0.48, 0.54 }, -- Moist Soil
    [4] = { 0.05, 0.24, 0.66 }, -- Sticky Soil
    [5] = { 0.14, 0.08, 0.48 }, -- Muddy / Saturated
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

RHM_MoistureMap.CROP_GRADIENT = buildGradientPalette(RHM_MoistureMap.CROP_COLORS, RHM_MoistureMap.GRADIENT_STEPS)
RHM_MoistureMap.SOIL_GRADIENT = buildGradientPalette(RHM_MoistureMap.SOIL_COLORS, RHM_MoistureMap.GRADIENT_STEPS)

local BAKE_BUDGET_SEC = 0.0045
local BG_BAKE_BUDGET_SEC = 0.0014
local PREWARM_DELAY_MS = 4500
local BG_MOISTURE_MIN_INTERVAL_MS = 150000
local BG_HOUR_MIN_INTERVAL_MS = 60000
local BG_FIELD_MIN_INTERVAL_MS = 30000
local AUTO_REFRESH_MS = 300000
local OVERLAY_ALPHA = 0.92

local function nowSec()
    if getTimeSec ~= nil then
        return getTimeSec()
    end
    return (g_time or 0) * 0.001
end

local function clamp(val, lo, hi)
    if val < lo then
        return lo
    elseif val > hi then
        return hi
    end
    return val
end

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

function RHM_MoistureMap.getPalette(layer)
    if layer == RHM_MoistureMap.LAYER_FIELDS then
        return RHM_MoistureMap.FIELD_COLORS
    elseif layer == RHM_MoistureMap.LAYER_SOIL then
        return RHM_MoistureMap.SOIL_COLORS
    end
    return RHM_MoistureMap.CROP_COLORS
end

function RHM_MoistureMap.getTierColor(layer, tier)
    local palette = RHM_MoistureMap.getPalette(layer)
    return palette[tier] or palette[1]
end

function RHM_MoistureMap.getGradientColor(layer, level)
    local grad = (layer == RHM_MoistureMap.LAYER_SOIL) and RHM_MoistureMap.SOIL_GRADIENT or RHM_MoistureMap.CROP_GRADIENT
    return grad[level] or grad[1]
end

function RHM_MoistureMap.new()
    local self = setmetatable({}, RHM_MoistureMap_mt)

    self.activeLayer = RHM_MoistureMap.LAYER_CROP
    self.isInitialized = false

    self.terrainSize = 2048
    self.terrainNode = nil
    self.gridSize = 384
    self.cellSize = 2048 / 384
    self.coarseSize = 128
    self.coarseCellSize = 16.0

    -- Native GPU BitVectorMap + DensityMapVisualizationOverlay pipeline
    self.useNativeOverlay = false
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

    -- Layer 3 (My Fields) native GPU BitVectorMap + dual fill/border visualization overlays
    self.fieldsBitMap = nil
    self.fieldsModifier = nil
    self.fieldsFillVisOverlay = nil
    self.fieldsBorderVisOverlay = nil
    self._fieldsVisGenerating = false
    self._fieldsVisReady = false
    self._fieldsBakedVersion = -1
    self._fieldsPass1Job = nil
    self._fieldsBorderJob = nil
    self._subRowStates = {}
    self._fieldRow = {}
    self._fieldsSpans = {}
    self._fieldsSpanCount = 0

    -- Direct FieldDensityMap.GROUND_TYPE bitmask handle (cursor & fallback clipping)
    self.groundTypeMapId = nil
    self.groundTypeMask = nil

    -- Fallback 2D RLE pixel overlay
    self.spanOverlay = nil
    self.spanOverlayId = nil

    -- Static coarse (128x128) terrain relief, aspect, soil texture offset & height cache
    self.coarseRelief = {}
    self.coarseNorthSlope = {}
    self.coarseSoilTex = {}
    self.coarseHeight = {}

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
        addConsoleCommand("rhmMapMode", "Inspect Moisture Heatmap diagnostics or force rebake [rebuild]", "consoleCommandMapMode", self)
        self._consoleCmdRegistered = true
    end

    return self
end

function RHM_MoistureMap:setMenuOpen(isOpen)
    self.isMenuOpen = (isOpen == true)
end

function RHM_MoistureMap:tryStartBackgroundMoistureBake(isHourEvent)
    if not self.isInitialized or self.isMenuOpen or not self._prewarmDone then
        return
    end
    local forceInitialSync = (self._awaitingInitialClientSync == true)
    if forceInitialSync then
        self._awaitingInitialClientSync = false
        if self:isMoistureEnabled() and not (self.isBaking or self._fieldsPass1Job ~= nil or self._fieldsBorderJob ~= nil or self._fieldsVisGenerating or self._visGenerating) then
            self._bgMoistureDirty = false
            self:startBake()
            return
        end
    end
    if not self:isMoistureEnabled() or not self.hasBakedOnce then
        self._bgMoistureDirty = false
        return
    end
    if self.isBaking or self._fieldsPass1Job ~= nil or self._fieldsBorderJob ~= nil or self._fieldsVisGenerating or self._visGenerating then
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
    local hourRefresh = (isHourEvent or self._bgMoistureDirty == true) and (sinceLastBake >= BG_HOUR_MIN_INTERVAL_MS)
    local shiftedRefresh = (sinceLastBake >= BG_MOISTURE_MIN_INTERVAL_MS) and (
        math.abs(straw - self.lastBakedStraw) >= 0.04
        or math.abs(grain - self.lastBakedGrain) >= 0.03
        or math.abs(soil - self.lastBakedSoil) >= 0.025
    )
    if hourRefresh or shiftedRefresh then
        self._bgMoistureDirty = false
        self:startBake()
    elseif isHourEvent then
        self._bgMoistureDirty = true
    end
end

function RHM_MoistureMap:onMoistureStateChanged()
    self:tryStartBackgroundMoistureBake(false)
end

function RHM_MoistureMap:onHourChanged()
    self._bgMoistureDirty = true
    self:tryStartBackgroundMoistureBake(true)
end

function RHM_MoistureMap:delete()
    if g_messageCenter ~= nil then
        g_messageCenter:unsubscribeAll(self)
    end
    if self._consoleCmdRegistered and removeConsoleCommand ~= nil then
        removeConsoleCommand("rhmMapMode")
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

function RHM_MoistureMap:isMoistureEnabled()
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    if settings and settings.enableMoisture == false then
        return false
    end
    return true
end

function RHM_MoistureMap:isUsingExternalSource()
    if RHM_MoistureAdapter and RHM_MoistureAdapter.isUsingExternalProvider then
        return RHM_MoistureAdapter.isUsingExternalProvider()
    end
    return false
end

function RHM_MoistureMap:getMoistureSystem()
    return g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem or nil
end

function RHM_MoistureMap:ensureInitialized()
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

        self.surfaceBitMap = createBitVectorMap("rhmMoistureSurface")
        self.soilBitMap = createBitVectorMap("rhmMoistureSoil")
        if self.surfaceBitMap ~= nil and self.surfaceBitMap ~= 0 and self.soilBitMap ~= nil and self.soilBitMap ~= 0 then
            loadBitVectorMapNew(self.surfaceBitMap, visRes, visRes, 5, false)
            loadBitVectorMapNew(self.soilBitMap, visRes, visRes, 5, false)

            self.surfaceModifier = DensityMapModifier.new(self.surfaceBitMap, 0, 5, terrainNode)
            self.soilModifier = DensityMapModifier.new(self.soilBitMap, 0, 5, terrainNode)
            self.groundTypeFilter = DensityMapFilter.new(self.groundTypeMapId, groundTypeFirstCh, groundTypeNumCh)
            self.groundTypeFilter:setValueCompareParams(DensityValueCompareType.GREATER, 0)
            self.visOverlay = createDensityMapVisualizationOverlay("rhmMoistureVis", visRes, visRes)

            self.fieldsBitMap = createBitVectorMap("rhmFieldsVisMap")
            if self.fieldsBitMap ~= nil and self.fieldsBitMap ~= 0 then
                loadBitVectorMapNew(self.fieldsBitMap, visRes, visRes, 5, false)
                self.fieldsModifier = DensityMapModifier.new(self.fieldsBitMap, 0, 5, terrainNode)
                self.fieldsFillVisOverlay = createDensityMapVisualizationOverlay("rhmFieldsFillVis", visRes, visRes)
                self.fieldsBorderVisOverlay = createDensityMapVisualizationOverlay("rhmFieldsBorderVis", visRes, visRes)
            end

            if self.visOverlay ~= nil and self.visOverlay ~= 0 then
                self.useNativeOverlay = true
                self.gridSize = 384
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

function RHM_MoistureMap:getBakeProgress()
    if not self.isBaking then
        return self.hasBakedOnce and 1.0 or 0.0
    end
    if self.gridSize <= 0 then
        return 0.0
    end
    local progress = ((self.bakeRow or 0) + (self.bakeCol or 0) / self.gridSize) / self.gridSize
    return math.max(0.0, math.min(1.0, progress))
end

function RHM_MoistureMap:getQualitativeConditionKey()
    local sys = self:getMoistureSystem()
    if sys == nil then
        return "rhm_map_cond_dry"
    end
    if sys.lastIsRaining or (sys.lastPrecipIntensity or 0) > 0.03 then
        return "rhm_map_cond_rain"
    end
    if (sys.soilFrost or 0.0) >= 0.28 then
        return "rhm_map_cond_frozen"
    end
    local straw = sys.strawWetness or 0.0
    local delta = sys.lastStrawDeltaPerHour or 0.0
    if straw >= 0.45 then
        if delta < -0.05 then
            return "rhm_map_cond_drying"
        end
        return "rhm_map_cond_dew"
    end
    if (sys.cropRainRetention or 0.0) >= 0.25 or straw >= 0.22 then
        return "rhm_map_cond_drying"
    end
    if (sys.drynessIndex or 0.0) >= 0.55 and straw < 0.22 and (sys.cropRainRetention or 0.0) < 0.10 then
        return "rhm_map_cond_overdry"
    end
    return "rhm_map_cond_dry"
end

local function isFieldGroundAt(self, wx, wz)
    if self.groundTypeMapId ~= nil and self.groundTypeMask ~= nil and getDensityAtWorldPos ~= nil and bit32 ~= nil then
        return bit32.band(getDensityAtWorldPos(self.groundTypeMapId, wx, 0, wz), self.groundTypeMask) ~= 0
    end
    return FSDensityMapUtil ~= nil
        and FSDensityMapUtil.getFieldDataAtWorldPosition ~= nil
        and FSDensityMapUtil.getFieldDataAtWorldPosition(wx, 0, wz) == true
end

local function classifySurfaceLevel(surfaceIndex)
    local norm = clamp(surfaceIndex or 0.0, 0.0, 1.0)
    return math.floor(norm * (RHM_MoistureMap.GRADIENT_STEPS - 1) + 0.5) + 1
end

local function classifySoilLevel(soilPct)
    local norm = clamp(((soilPct or 18.0) - 13.0) / 20.0, 0.0, 1.0)
    return math.floor(norm * (RHM_MoistureMap.GRADIENT_STEPS - 1) + 0.5) + 1
end

local function levelToTier(level)
    local t = math.floor(((level - 1) / (RHM_MoistureMap.GRADIENT_STEPS - 1)) * 4 + 0.5) + 1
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

function RHM_MoistureMap:getOrPopulateCoarseCell(moistureSys, cix, ciz, trackElev)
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
        soilTex = RHM_MoistureSystem.getSoilTypeOffsetPct(soilTypeIdx)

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

function RHM_MoistureMap:sampleCoarseBilinear(moistureSys, wx, wz, trackElev)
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

function RHM_MoistureMap:inspectWorldPos(wx, wz, layer)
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

    local microTag = RHM_MoistureSystem.classifyMicroTag(relief, northSlope)
    if microTag == "flat" and ((self._maxFieldY or 0.0) - (self._minFieldY or 0.0)) >= 1.5 then
        if elevDelta >= 0.22 then
            microTag = "lowland"
        elseif elevDelta <= -0.22 then
            microTag = "hilltop"
        end
    end

    local isSoil = ((layer or self.activeLayer) == RHM_MoistureMap.LAYER_SOIL)
    local level = isSoil and classifySoilLevel(soilPct) or classifySurfaceLevel(surfaceIndex)
    local tier = levelToTier(level)

    return true, microTag, tier, level
end

local function writeRowSpansToBitMap(modifier, filter, rowVals, gridSize, halfSize, cellSize, wz0, wz1)
    if modifier == nil or filter == nil then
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
                modifier:executeSet(spanVal, filter)
            end
            spanStart = ix
            spanVal = v
        end
    end

    if spanVal > 0 then
        local wx0 = -halfSize + spanStart * cellSize
        local wx1 = halfSize
        modifier:setParallelogramWorldCoords(wx0, wz0, wx1, wz0, wx0, wz1, DensityCoordType.POINT_POINT_POINT)
        modifier:executeSet(spanVal, filter)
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

function RHM_MoistureMap:bakeRowChunk(iz, ixStart, ixEnd)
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
        -- Native GPU C++ masking: skip purely non-field cells outside a 1-cell border margin while keeping diagonal edges sharp
        local halfCell = cellSize * 0.52
        for ix = cStart, cEnd - 1 do
            local wxCenter = -halfSize + (ix + 0.5) * cellSize
            local onField = isFieldGroundAt(self, wxCenter, wzCenter)
            if onField then
                self._bakeFieldCells = self._bakeFieldCells + 1
                self._bakeCropCells = self._bakeCropCells + 1
                self._bakeSoilCells = self._bakeSoilCells + 1
            end

            if onField
                or isFieldGroundAt(self, wxCenter - halfCell, wzCenter - halfCell)
                or isFieldGroundAt(self, wxCenter + halfCell, wzCenter - halfCell)
                or isFieldGroundAt(self, wxCenter - halfCell, wzCenter + halfCell)
                or isFieldGroundAt(self, wxCenter + halfCell, wzCenter + halfCell) then
                local relief, northSlope, soilTex, h0 = self:sampleCoarseBilinear(moistureSys, wxCenter, wzCenter, false)
                local elevDelta = getElevDelta(self, h0)
                local spotNoise = moistureSys:sampleSpatialNoise(wxCenter, wzCenter)
                local surfaceIndex, soilPct = moistureSys:evaluateLandscapeMoisture(relief, northSlope, 0, spotNoise, elevDelta, soilTex)

                cropRow[ix + 1] = classifySurfaceLevel(surfaceIndex)
                soilRow[ix + 1] = classifySoilLevel(soilPct)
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
                local surfaceIndex, soilPct = moistureSys:evaluateLandscapeMoisture(relief, northSlope, 0, spotNoise, elevDelta, soilTex)

                cropRow[ix + 1] = classifySurfaceLevel(surfaceIndex)
                soilRow[ix + 1] = classifySoilLevel(soilPct)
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

function RHM_MoistureMap:bakeRowStep(iz)
    self:bakeRowChunk(iz, 0, self.gridSize)
end

function RHM_MoistureMap:rebuildVisOverlay(layer)
    if not self.useNativeOverlay or self.visOverlay == nil then
        return
    end
    local targetLayer = (layer == RHM_MoistureMap.LAYER_SOIL) and RHM_MoistureMap.LAYER_SOIL or RHM_MoistureMap.LAYER_CROP
    local targetMap = (targetLayer == RHM_MoistureMap.LAYER_SOIL) and self.soilBitMap or self.surfaceBitMap
    if targetMap == nil then
        return
    end

    resetDensityMapVisualizationOverlay(self.visOverlay)
    local palette = (targetLayer == RHM_MoistureMap.LAYER_SOIL) and RHM_MoistureMap.SOIL_GRADIENT or RHM_MoistureMap.CROP_GRADIENT
    for level = 1, RHM_MoistureMap.GRADIENT_STEPS do
        local col = palette[level] or palette[1]
        setDensityMapVisualizationOverlayStateColor(self.visOverlay, targetMap, 0, 0, 0, 5, level, col[1], col[2], col[3])
    end

    generateDensityMapVisualizationOverlay(self.visOverlay)
    self._visGenerating = true
    self._visLayer = targetLayer

    if getIsDensityMapVisualizationOverlayReady(self.visOverlay) then
        self._visGenerating = false
        self._visReady = true
    end
end

function RHM_MoistureMap:precomputeFieldElevationBaseline()
    if self._elevBakedOnce or self.terrainNode == nil or getTerrainHeightAtWorldPos == nil then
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

    for ciz = 0, coarseSize - 1 do
        local cz = -halfSize + (ciz + 0.5) * coarseCellSize
        for cix = 0, coarseSize - 1 do
            local cx = -halfSize + (cix + 0.5) * coarseCellSize
            if isFieldGroundAt(self, cx, cz) then
                local h0 = getTerrainHeightAtWorldPos(terrainNode, cx, 0, cz) or 0.0
                self._elevSum = self._elevSum + h0
                self._elevCount = self._elevCount + 1
                if self._minFieldY == nil or h0 < self._minFieldY then
                    self._minFieldY = h0
                end
                if self._maxFieldY == nil or h0 > self._maxFieldY then
                    self._maxFieldY = h0
                end
            end
        end
    end

    if self._elevCount >= 16 then
        self.meanFieldY = self._elevSum / self._elevCount
    else
        self.meanFieldY = 0.0
    end
    self._elevBakedOnce = true
end

function RHM_MoistureMap:startBake()
    if not self:ensureInitialized() then
        return
    end
    self:precomputeFieldElevationBaseline()
    self.isBaking = true
    self.bakeRow = 0
    self.bakeCol = 0
    self._bgMoistureDirty = false
    self._bakeFieldCells = 0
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

function RHM_MoistureMap.getFieldCategory(comp)
    if comp == nil then
        return 1
    end
    if comp.isContract then
        return 4
    elseif comp.isCustom then
        return 3
    elseif comp.memberFieldIds ~= nil and #comp.memberFieldIds > 1 then
        return 2
    end
    return 1
end

function RHM_MoistureMap:onFieldScanCompleted(scanner)
    self._fieldsBakedVersion = -1
    if self.activeLayer == RHM_MoistureMap.LAYER_FIELDS or self.isInitialized then
        self:bakeFieldsFromScanner(scanner)
    end
end

function RHM_MoistureMap:finalizeFieldsVisOverlays()
    if not self.useNativeOverlay or self.fieldsFillVisOverlay == nil or self.fieldsBorderVisOverlay == nil then
        return
    end
    resetDensityMapVisualizationOverlay(self.fieldsFillVisOverlay)
    resetDensityMapVisualizationOverlay(self.fieldsBorderVisOverlay)
    for cat = 1, 4 do
        local fillCol = RHM_MoistureMap.FIELD_COLORS[cat]
        local borderCol = RHM_MoistureMap.FIELD_BORDER_COLORS[cat] or fillCol
        setDensityMapVisualizationOverlayStateColor(self.fieldsFillVisOverlay, self.fieldsBitMap, 0, 0, 0, 5, cat, fillCol[1], fillCol[2], fillCol[3])
        setDensityMapVisualizationOverlayStateColor(self.fieldsFillVisOverlay, self.fieldsBitMap, 0, 0, 0, 5, 4 + cat, fillCol[1], fillCol[2], fillCol[3])
        setDensityMapVisualizationOverlayStateColor(self.fieldsBorderVisOverlay, self.fieldsBitMap, 0, 0, 0, 5, 4 + cat, borderCol[1], borderCol[2], borderCol[3])
    end
    generateDensityMapVisualizationOverlay(self.fieldsFillVisOverlay)
    generateDensityMapVisualizationOverlay(self.fieldsBorderVisOverlay)
    self._fieldsVisGenerating = true
    if getIsDensityMapVisualizationOverlayReady(self.fieldsFillVisOverlay)
        and getIsDensityMapVisualizationOverlayReady(self.fieldsBorderVisOverlay) then
        self._fieldsVisGenerating = false
        self._fieldsVisReady = true
    end
end

function RHM_MoistureMap:stepFieldsBorderBake(unbudgeted)
    local job = self._fieldsBorderJob
    if job == nil then
        return
    end
    if self.fieldsModifier == nil or self.groundTypeFilter == nil then
        self._fieldsBorderJob = nil
        return
    end

    local tStart = nowSec()
    local halfSize = job.halfSize
    local step = job.step
    local subN = job.subN
    local subStep = job.subStep
    local rOuter = job.borderRadiusM
    local rDiag = rOuter * 0.70710678
    local rInner = rOuter * 0.55
    local compById = job.compById
    local catByCompId = job.catByCompId
    local subStates = self._subRowStates
    local fmlMgr = g_farmlandManager

    local processed = 0
    while job.cursor <= job.total do
        local k = job.cursor
        job.cursor = k + 1

        local gx = job.gx[k]
        local gz = job.gz[k]
        local cid = job.cid[k]
        local isMargin = job.isMargin[k]
        local comp = compById[cid]
        local cat = catByCompId[cid]

        if comp ~= nil and cat ~= nil then
            local cellX0 = -halfSize + gx * step
            local cellZ0 = -halfSize + gz * step
            local fmlIds = comp.farmlandIds
            local hasFmlFilter = (fmlMgr ~= nil and fmlMgr.getFarmlandIdAtWorldPosition ~= nil and fmlIds ~= nil and next(fmlIds) ~= nil)

            for sz = 0, subN - 1 do
                local wz0 = cellZ0 + sz * subStep
                local wz1 = wz0 + subStep
                local wz = wz0 + subStep * 0.5
                local anyInSubRow = false

                for sx = 0, subN - 1 do
                    local wx0 = cellX0 + sx * subStep
                    local wx = wx0 + subStep * 0.5
                    local state = 0

                    if isFieldGroundAt(self, wx, wz) then
                        local validOwner = true
                        if isMargin and hasFmlFilter then
                            local fml = fmlMgr:getFarmlandIdAtWorldPosition(wx, wz) or 0
                            if fml > 0 and fmlIds[fml] ~= true then
                                validOwner = false
                            end
                        end

                        if validOwner then
                            anyInSubRow = true
                            local isBorder = false

                            -- 8 Euclidean outer compass checks + 4 half-radius checks for smooth curved outlines
                            if (not isFieldGroundAt(self, wx - rOuter, wz))
                                or (not isFieldGroundAt(self, wx + rOuter, wz))
                                or (not isFieldGroundAt(self, wx, wz - rOuter))
                                or (not isFieldGroundAt(self, wx, wz + rOuter))
                                or (not isFieldGroundAt(self, wx - rDiag, wz - rDiag))
                                or (not isFieldGroundAt(self, wx + rDiag, wz - rDiag))
                                or (not isFieldGroundAt(self, wx - rDiag, wz + rDiag))
                                or (not isFieldGroundAt(self, wx + rDiag, wz + rDiag))
                                or (not isFieldGroundAt(self, wx - rInner, wz))
                                or (not isFieldGroundAt(self, wx + rInner, wz))
                                or (not isFieldGroundAt(self, wx, wz - rInner))
                                or (not isFieldGroundAt(self, wx, wz + rInner)) then
                                isBorder = true
                            elseif hasFmlFilter then
                                local f0 = fmlMgr:getFarmlandIdAtWorldPosition(wx - rOuter, wz) or 0
                                local f1 = fmlMgr:getFarmlandIdAtWorldPosition(wx + rOuter, wz) or 0
                                local f2 = fmlMgr:getFarmlandIdAtWorldPosition(wx, wz - rOuter) or 0
                                local f3 = fmlMgr:getFarmlandIdAtWorldPosition(wx, wz + rOuter) or 0
                                if (f0 > 0 and fmlIds[f0] ~= true)
                                    or (f1 > 0 and fmlIds[f1] ~= true)
                                    or (f2 > 0 and fmlIds[f2] ~= true)
                                    or (f3 > 0 and fmlIds[f3] ~= true) then
                                    isBorder = true
                                end
                            end

                            state = isBorder and (4 + cat) or cat
                        end
                    end
                    subStates[sx + 1] = state
                end

                if anyInSubRow then
                    local spanStart = 0
                    local spanVal = subStates[1]
                    for sx = 1, subN - 1 do
                        local v = subStates[sx + 1]
                        if v ~= spanVal then
                            if spanVal > 0 then
                                local wx0 = cellX0 + spanStart * subStep
                                local wx1 = cellX0 + sx * subStep
                                self.fieldsModifier:setParallelogramWorldCoords(wx0, wz0, wx1, wz0, wx0, wz1, DensityCoordType.POINT_POINT_POINT)
                                self.fieldsModifier:executeSet(spanVal, self.groundTypeFilter)
                            end
                            spanStart = sx
                            spanVal = v
                        end
                    end
                    if spanVal > 0 then
                        local wx0 = cellX0 + spanStart * subStep
                        local wx1 = cellX0 + subN * subStep
                        self.fieldsModifier:setParallelogramWorldCoords(wx0, wz0, wx1, wz0, wx0, wz1, DensityCoordType.POINT_POINT_POINT)
                        self.fieldsModifier:executeSet(spanVal, self.groundTypeFilter)
                    end
                end
            end
        end

        processed = processed + 1
        if not unbudgeted then
            local budget = self.isMenuOpen and BAKE_BUDGET_SEC or BG_BAKE_BUDGET_SEC
            local checkMod = self.isMenuOpen and 8 or 4
            if (processed % checkMod) == 0 and (nowSec() - tStart) >= budget then
                break
            end
        end
    end

    if job.cursor > job.total then
        self._fieldsBorderJob = nil
        self._fieldsBakedVersion = job.scanVersion or 0
        self:finalizeFieldsVisOverlays()
    end
end

function RHM_MoistureMap:stepFieldsPass1Bake(unbudgeted)
    local job = self._fieldsPass1Job
    if job == nil then
        return
    end

    local tStart = nowSec()
    local budget = self.isMenuOpen and BAKE_BUDGET_SEC or BG_BAKE_BUDGET_SEC
    local gridDim = job.gridDim
    local step = job.step
    local halfSize = job.halfSize
    local minGx, maxGx = job.minGx, job.maxGx
    local maxGz = job.maxGz
    local compById = job.compById
    local cellToComp = job.cellToComp
    local catByCompId = job.catByCompId
    local rowBuf = self._fieldRow
    local useNative = job.useNative
    local checkRing = job.checkRing
    local ring = job.ring
    local jobGx, jobGz, jobCid, jobIsMargin = job.jobGx, job.jobGz, job.jobCid, job.jobIsMargin
    local jobCount = job.jobCount

    while job.gz <= maxGz do
        local gz = job.gz
        job.gz = gz + 1

        local rowOff = gz * gridDim
        local anyInRow = false
        for gx = minGx, maxGx do
            local idx = rowOff + gx + 1
            local cid = cellToComp[idx]
            local cat = (cid ~= nil and compById[cid] ~= nil) and catByCompId[cid] or nil
            if cat ~= nil then
                anyInRow = true
                if useNative then
                    -- Pass 1: Fast horizontal interior fill across entire component; Pass 2 refines curved boundaries
                    rowBuf[gx + 1] = cat
                    local isNearBoundary = (gx < checkRing or gx >= (gridDim - checkRing) or gz < checkRing or gz >= (gridDim - checkRing))
                    if not isNearBoundary then
                        for dz = -checkRing, checkRing do
                            local rOff = (gz + dz) * gridDim
                            for dx = -checkRing, checkRing do
                                if cellToComp[rOff + (gx + dx) + 1] ~= cid then
                                    isNearBoundary = true
                                    break
                                end
                            end
                            if isNearBoundary then break end
                        end
                    end
                    if isNearBoundary then
                        jobCount = jobCount + 1
                        jobGx[jobCount] = gx
                        jobGz[jobCount] = gz
                        jobCid[jobCount] = cid
                        jobIsMargin[jobCount] = false
                    end
                else
                    local isBorder = false
                    if gx < ring or gx >= (gridDim - ring) or gz < ring or gz >= (gridDim - ring) then
                        isBorder = true
                    else
                        for d = 1, ring do
                            if cellToComp[rowOff + (gx - d) + 1] ~= cid
                                or cellToComp[rowOff + (gx + d) + 1] ~= cid
                                or cellToComp[(gz - d) * gridDim + gx + 1] ~= cid
                                or cellToComp[(gz + d) * gridDim + gx + 1] ~= cid then
                                isBorder = true
                                break
                            end
                        end
                    end
                    rowBuf[gx + 1] = isBorder and (4 + cat) or cat
                end
            else
                rowBuf[gx + 1] = 0
                if useNative then
                    -- Collect empty outer 1-cell margin next to any component to smooth fractional diagonal borders
                    local neighborCid = nil
                    for dz = -1, 1 do
                        local tz = gz + dz
                        if tz >= 0 and tz < gridDim then
                            local rOff = tz * gridDim
                            for dx = -1, 1 do
                                if dx ~= 0 or dz ~= 0 then
                                    local tx = gx + dx
                                    if tx >= 0 and tx < gridDim then
                                        local nCid = cellToComp[rOff + tx + 1]
                                        if nCid ~= nil and compById[nCid] ~= nil then
                                            neighborCid = nCid
                                            break
                                        end
                                    end
                                end
                            end
                        end
                        if neighborCid ~= nil then break end
                    end
                    if neighborCid ~= nil then
                        jobCount = jobCount + 1
                        jobGx[jobCount] = gx
                        jobGz[jobCount] = gz
                        jobCid[jobCount] = neighborCid
                        jobIsMargin[jobCount] = true
                    end
                end
            end
        end

        if anyInRow then
            if useNative then
                local wz0 = -halfSize + gz * step
                local wz1 = (gz + 1 < gridDim) and (-halfSize + (gz + 1) * step) or halfSize
                local spanStart = minGx
                local spanVal = rowBuf[minGx + 1]
                for ix = minGx + 1, maxGx do
                    local v = rowBuf[ix + 1]
                    if v ~= spanVal then
                        if spanVal > 0 then
                            local wx0 = -halfSize + spanStart * step
                            local wx1 = -halfSize + ix * step
                            self.fieldsModifier:setParallelogramWorldCoords(wx0, wz0, wx1, wz0, wx0, wz1, DensityCoordType.POINT_POINT_POINT)
                            self.fieldsModifier:executeSet(spanVal, self.groundTypeFilter)
                        end
                        spanStart = ix
                        spanVal = v
                    end
                end
                if spanVal > 0 then
                    local wx0 = -halfSize + spanStart * step
                    local wx1 = -halfSize + (maxGx + 1) * step
                    self.fieldsModifier:setParallelogramWorldCoords(wx0, wz0, wx1, wz0, wx0, wz1, DensityCoordType.POINT_POINT_POINT)
                    self.fieldsModifier:executeSet(spanVal, self.groundTypeFilter)
                end
            else
                -- RLE fallback grid recording
                local spanStart = minGx
                local spanVal = rowBuf[minGx + 1]
                for ix = minGx + 1, maxGx do
                    local v = rowBuf[ix + 1]
                    if v ~= spanVal then
                        if spanVal > 0 then
                            local base = self._fieldsSpanCount * 4
                            self._fieldsSpans[base + 1] = spanStart
                            self._fieldsSpans[base + 2] = ix
                            self._fieldsSpans[base + 3] = gz
                            self._fieldsSpans[base + 4] = spanVal
                            self._fieldsSpanCount = self._fieldsSpanCount + 1
                        end
                        spanStart = ix
                        spanVal = v
                    end
                end
                if spanVal > 0 then
                    local base = self._fieldsSpanCount * 4
                    self._fieldsSpans[base + 1] = spanStart
                    self._fieldsSpans[base + 2] = maxGx + 1
                    self._fieldsSpans[base + 3] = gz
                    self._fieldsSpans[base + 4] = spanVal
                    self._fieldsSpanCount = self._fieldsSpanCount + 1
                end
            end
        end

        if (not unbudgeted) and (nowSec() - tStart) >= budget then
            break
        end
    end

    job.jobCount = jobCount

    if job.gz > maxGz then
        self._fieldsPass1Job = nil
        self._fieldsScanGridDim = gridDim

        if useNative then
            if jobCount > 0 then
                local pixStep = self.terrainSize / self.visResolution
                local subN = math.max(2, math.min(4, math.floor(step / pixStep + 0.5)))
                self._fieldsBorderJob = {
                    compById = compById,
                    catByCompId = catByCompId,
                    gx = jobGx,
                    gz = jobGz,
                    cid = jobCid,
                    isMargin = jobIsMargin,
                    cursor = 1,
                    total = jobCount,
                    halfSize = halfSize,
                    step = step,
                    subN = subN,
                    subStep = step / subN,
                    borderRadiusM = job.borderRadiusM,
                    scanVersion = job.scanVersion
                }
            else
                self._fieldsBakedVersion = job.scanVersion
                self:finalizeFieldsVisOverlays()
            end
        else
            self._fieldsBakedVersion = job.scanVersion
        end
    end
end

function RHM_MoistureMap:bakeFieldsFromScanner(scanner)
    if scanner == nil or not self:ensureInitialized() then
        return
    end

    local comps = scanner.clientFarmComponents or {}
    local compById = scanner.clientCompById or {}
    local cellToComp = scanner.clientCellToComp or {}
    local gridDim = scanner.gridDim or self.gridSize
    local step = scanner.step or self.cellSize
    local halfSize = self.terrainSize * 0.5

    self._fieldsSpanCount = 0
    if #comps == 0 then
        self._fieldsVisReady = false
    end
    self._fieldsVisGenerating = false
    self._fieldsPass1Job = nil
    self._fieldsBorderJob = nil

    if self.useNativeOverlay and self.fieldsModifier ~= nil then
        self.fieldsModifier:setParallelogramWorldCoords(-halfSize, -halfSize, halfSize, -halfSize, -halfSize, halfSize, DensityCoordType.POINT_POINT_POINT)
        self.fieldsModifier:executeSet(0)
    end

    if #comps == 0 then
        self._fieldsBakedVersion = scanner.clientScanVersion or 0
        if self.useNativeOverlay and self.fieldsFillVisOverlay ~= nil and self.fieldsBorderVisOverlay ~= nil then
            resetDensityMapVisualizationOverlay(self.fieldsFillVisOverlay)
            resetDensityMapVisualizationOverlay(self.fieldsBorderVisOverlay)
            generateDensityMapVisualizationOverlay(self.fieldsFillVisOverlay)
            generateDensityMapVisualizationOverlay(self.fieldsBorderVisOverlay)
            self._fieldsVisGenerating = true
        end
        return
    end

    -- Precompute union bounding box expanded by 1 coarse cell for smooth sub-pixel outer contour dilation
    local minGx, maxGx = gridDim - 1, 0
    local minGz, maxGz = gridDim - 1, 0
    local catByCompId = {}
    for _, comp in ipairs(comps) do
        catByCompId[comp.id] = RHM_MoistureMap.getFieldCategory(comp)
        if comp.minGx < minGx then minGx = comp.minGx end
        if comp.maxGx > maxGx then maxGx = comp.maxGx end
        if comp.minGz < minGz then minGz = comp.minGz end
        if comp.maxGz > maxGz then maxGz = comp.maxGz end
    end
    minGx = math.max(0, minGx - 1)
    maxGx = math.min(gridDim - 1, maxGx + 1)
    minGz = math.max(0, minGz - 1)
    maxGz = math.min(gridDim - 1, maxGz + 1)

    local rowBuf = self._fieldRow
    for ix = 1, gridDim do
        rowBuf[ix] = 0
    end

    local useNative = (self.useNativeOverlay and self.fieldsModifier ~= nil and self.groundTypeFilter ~= nil)
    local borderRadiusM = (self.terrainSize <= 2048) and 2.8 or 4.5
    local checkRing = math.max(1, math.ceil(borderRadiusM / step))
    local ring = (step <= 2.0) and 2 or 1

    self._fieldsPass1Job = {
        gz = minGz,
        minGx = minGx,
        maxGx = maxGx,
        minGz = minGz,
        maxGz = maxGz,
        gridDim = gridDim,
        step = step,
        halfSize = halfSize,
        compById = compById,
        cellToComp = cellToComp,
        catByCompId = catByCompId,
        useNative = useNative,
        borderRadiusM = borderRadiusM,
        checkRing = checkRing,
        ring = ring,
        jobGx = {},
        jobGz = {},
        jobCid = {},
        jobIsMargin = {},
        jobCount = 0,
        scanVersion = scanner.clientScanVersion or 0
    }
end

function RHM_MoistureMap:ensureUpToDate(layer, forceRebuild)
    local targetLayer = layer or RHM_MoistureMap.LAYER_CROP
    if targetLayer ~= RHM_MoistureMap.LAYER_CROP and targetLayer ~= RHM_MoistureMap.LAYER_SOIL and targetLayer ~= RHM_MoistureMap.LAYER_FIELDS then
        targetLayer = RHM_MoistureMap.LAYER_CROP
    end
    self.activeLayer = targetLayer

    if targetLayer == RHM_MoistureMap.LAYER_FIELDS then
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
        or (forceRebuild == true)
        or (self._bgMoistureDirty == true)
        or (math.abs(straw - self.lastBakedStraw) >= 0.03)
        or (math.abs(grain - self.lastBakedGrain) >= 0.025)
        or (math.abs(soil - self.lastBakedSoil) >= 0.02)
        or ((curTime - (self.lastBakeTimeMs or -1)) >= AUTO_REFRESH_MS)

    if stale then
        if not self.isBaking or forceRebuild == true then
            self:startBake()
        end
    elseif self.useNativeOverlay and self.hasBakedOnce and self._visLayer ~= targetLayer then
        self:rebuildVisOverlay(targetLayer)
    end
end

function RHM_MoistureMap:update(dt)
    if g_currentMission == nil or not g_currentMission:getIsClient() then
        return
    end

    local nowMs = g_time or 0
    if self._lastUpdateTimeMs == nowMs then
        return
    end
    self._lastUpdateTimeMs = nowMs

    local diag = RHM_DiagnosticTool
    local t0 = (diag and diag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil
    self:_updateStep(dt, nowMs)
    if t0 ~= nil then
        diag.perfSample("moistureMap", (getTimeSec() - t0) * 1000.0)
    end
end

function RHM_MoistureMap:_updateStep(dt, nowMs)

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
                        local curSig = RHM_FieldScanner.getActiveContractSignature(activeFarm)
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

    if self.useNativeOverlay and self._fieldsVisGenerating and self.fieldsFillVisOverlay ~= nil and self.fieldsBorderVisOverlay ~= nil then
        if getIsDensityMapVisualizationOverlayReady(self.fieldsFillVisOverlay)
            and getIsDensityMapVisualizationOverlayReady(self.fieldsBorderVisOverlay) then
            self._fieldsVisGenerating = false
            self._fieldsVisReady = true
        end
    end

    if self._fieldsPass1Job ~= nil then
        self:stepFieldsPass1Bake()
    elseif self._fieldsBorderJob ~= nil then
        self:stepFieldsBorderBake()
    elseif self.activeLayer == RHM_MoistureMap.LAYER_FIELDS and not self._fieldsVisGenerating then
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

function RHM_MoistureMap:finishBake()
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

    if self.useNativeOverlay then
        local targetVisLayer = (self.activeLayer == RHM_MoistureMap.LAYER_SOIL) and RHM_MoistureMap.LAYER_SOIL or RHM_MoistureMap.LAYER_CROP
        self:rebuildVisOverlay(targetVisLayer)
    end

    local msg = string.format(
        "RHM [MoistureMap]: Baked %dx%d (%s %dpx) terrain=%.0f meanY=%.1f fields=%d surfSpans=%d soilSpans=%d",
        self.gridSize, self.gridSize,
        self.useNativeOverlay and "nativeGPU" or "RLE",
        self.useNativeOverlay and self.visResolution or self.gridSize,
        self.terrainSize, self.meanFieldY or 0.0, self._bakeFieldCells, self._cropSpanCount, self._soilSpanCount
    )
    if not self._loggedFirstBake and Logging and Logging.info then
        self._loggedFirstBake = true
        Logging.info(msg)
    elseif rhm_log then
        rhm_log(msg)
    end
end

function RHM_MoistureMap:prewarmOnMissionLoad()
    if g_currentMission == nil or not g_currentMission:getIsClient() then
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
            "RHM [MoistureMap]: Load-screen moisture prewarm finished in %.2fs (moisture=%s)",
            elapsed, tostring(moisturePrewarmed)
        ))
    end
end

function RHM_MoistureMap:prewarmFieldsSync(triggerName)
    if g_currentMission == nil or not g_currentMission:getIsClient() then
        return
    end
    if not self:ensureInitialized() then
        return
    end

    local activeFarm = resolveActiveFarmId()
    if activeFarm <= 0 then
        return
    end

    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner == nil or scanner.runClientFarmOverviewSync == nil then
        return
    end

    local curSig = RHM_FieldScanner.getActiveContractSignature(activeFarm)
    if self._fieldsPrewarmed == true
        and scanner.clientFarmId == activeFarm
        and scanner.clientSummary ~= nil
        and curSig == (scanner._lastClientContractSig or "") then
        if #(scanner.clientFarmComponents or {}) > 0 then
            return
        end
        local ownedFmls = RHM_FieldScanner.getOwnedFarmlandSet(activeFarm)
        if next(ownedFmls) == nil and curSig == "" then
            return
        end
    end

    local t0 = nowSec()
    local ok = scanner:runClientFarmOverviewSync(activeFarm)
    if self._fieldsPass1Job ~= nil then
        self:stepFieldsPass1Bake(true)
    end
    if self._fieldsBorderJob ~= nil then
        self:stepFieldsBorderBake(true)
    end

    self._fieldsPrewarmed = (ok == true)
    self._prewarmStage = 2
    self._prewarmDone = true

    local elapsed = math.max(0.0, nowSec() - t0)
    if Logging and Logging.info then
        local compCount = (scanner.clientFarmComponents ~= nil) and #scanner.clientFarmComponents or 0
        local cSig = (scanner._lastClientContractSig ~= nil and scanner._lastClientContractSig ~= "") and scanner._lastClientContractSig or "none"
        Logging.info(string.format(
            "RHM [MoistureMap]: My Fields prewarm finished in %.2fs (trigger=%s, farm=%d, comps=%d, contracts=%s)",
            elapsed, tostring(triggerName), activeFarm, compCount, cSig
        ))
    end
end

function RHM_MoistureMap:onCurrentMissionLoaded()
    self:prewarmFieldsSync("missionLoaded")
end

function RHM_MoistureMap:onCurrentMissionStart()
    self:prewarmFieldsSync("missionStart")
end

function RHM_MoistureMap:drawOverlay(ingameMap)
    if ingameMap == nil or ingameMap.fullScreenLayout == nil then
        return
    end

    local isFieldsLayer = (self.activeLayer == RHM_MoistureMap.LAYER_FIELDS)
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
                        local col = isBorder and (RHM_MoistureMap.FIELD_BORDER_COLORS[cat] or RHM_MoistureMap.FIELD_COLORS[cat]) or RHM_MoistureMap.FIELD_COLORS[cat]
                        col = col or RHM_MoistureMap.FIELD_COLORS[1]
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

    local isSoil = (self.activeLayer == RHM_MoistureMap.LAYER_SOIL)
    local spanCount = isSoil and self._soilSpanCount or self._cropSpanCount
    if spanCount <= 0 then
        return
    end

    local spanBuf = isSoil and self._soilSpans or self._cropSpans
    local palette = isSoil and RHM_MoistureMap.SOIL_GRADIENT or RHM_MoistureMap.CROP_GRADIENT
    local invGrid = 1.0 / self.gridSize
    local halfPadX = (g_pixelSizeX or 0.00052) * 0.70
    local halfPadY = (g_pixelSizeY or 0.00093) * 0.70

    local lastLevel = -1
    local count4 = spanCount * 4
    for base = 0, count4 - 1, 4 do
        local ix0 = spanBuf[base + 1]
        local ix1 = spanBuf[base + 2]
        local iz = spanBuf[base + 3]
        local level = spanBuf[base + 4]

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
                if level ~= lastLevel then
                    local col = palette[level] or palette[1]
                    setOverlayColor(overlayId, col[1], col[2], col[3], OVERLAY_ALPHA)
                    lastLevel = level
                end
                renderOverlay(overlayId, rx, ry, rx2 - rx, ry2 - ry)
            end
        end
    end
end

function RHM_MoistureMap:consoleCommandMapMode(modeArg)
    if modeArg ~= nil and string.lower(tostring(modeArg)) == "rebuild" then
        self._elevBakedOnce = false
        self:ensureUpToDate(self.activeLayer, true)
    end

    return string.format(
        "RHM [MoistureMap] init=%s native=%s visReady=%s baking=%s terrain=%s(%.0fm) grid=%d vis=%d meanY=%.1f span=%.1f fields=%d draws=%d rect=(%.3f,%.3f,%.3f,%.3f)",
        tostring(self.isInitialized),
        tostring(self.useNativeOverlay),
        tostring(self._visReady),
        tostring(self.isBaking),
        tostring(self.terrainNode),
        self.terrainSize or 0,
        self.gridSize or 0,
        self.visResolution or 0,
        self.meanFieldY or 0.0,
        (self._maxFieldY or 0.0) - (self._minFieldY or 0.0),
        self._bakeFieldCells or 0,
        self._lastDrawCalls or 0,
        self._lastMapX or 0,
        self._lastMapY or 0,
        self._lastMapW or 0,
        self._lastMapH or 0
    )
end
