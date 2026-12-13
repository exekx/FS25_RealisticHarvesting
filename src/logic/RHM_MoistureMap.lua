-- ============================================================================
-- RHM_MoistureMap.lua
-- Realistic Harvesting Mod - Informative 2-Layer Moisture Heatmap Engine (FS25)
-- ============================================================================
-- EN: Builds a native BitVectorMap + DensityMapVisualizationOverlay heatmap
--     (with automatic BitVectorMap verification and zero-allocation 2D span
--     rendering fallback) representing:
--       1. Crop Moisture (standing field crops colored relative to crop limits)
--       2. Soil Moisture (subsurface arable-layer wetness across field terrain)
--     Designed to remain strictly qualitative (no exact % numbers on the map)
--     so handheld meters stay essential for field-level verification.
--     Supports all map scales (1x / 2x / 4x / 8x / 16x) via adaptive grid/overlay
--     resolution, time-budgeted incremental baking, cached terrain metrics, and
--     horizontal RLE span writes.
-- UA: Будує нативну теплову карту BitVectorMap + DensityMapVisualizationOverlay
--     (з автоматичною перевіркою BitVectorMap та без-алокаційним резервним 2D
--     рендерингом RLE-смуг) із двома інформативними шарами:
--       1. Вологість культур (відносно безпечного порогу поточної культури)
--       2. Вологість ґрунту (підповерхнева вологість орного шару полів)
--     Карта не показує точних відсотків, зберігаючи цінність ручних вологомірів.
--     Адаптивно масштабується під будь-які карти (1x / 2x / 4x / 8x / 16x) з
--     лімітом часу на кадр, кешем рельєфу та RLE-записом смуг.
-- ============================================================================

RHM_MoistureMap = {}
local RHM_MoistureMap_mt = Class(RHM_MoistureMap)

RHM_MoistureMap.LAYER_CROP = 1
RHM_MoistureMap.LAYER_SOIL = 2

-- 5 intuitive harvest-readiness color zones (relative to crop safe moisture limit)
RHM_MoistureMap.CROP_COLORS = {
    [1] = { 0.16, 0.72, 0.32 }, -- Optimal / Dry
    [2] = { 0.56, 0.80, 0.18 }, -- Normal
    [3] = { 0.94, 0.76, 0.14 }, -- Damp
    [4] = { 0.90, 0.42, 0.14 }, -- Wet
    [5] = { 0.82, 0.18, 0.18 }, -- Too Wet / Critical
}

-- 5 soil hydrology color zones (matching RHM_MoistureSystem soil states)
RHM_MoistureMap.SOIL_COLORS = {
    [1] = { 0.84, 0.72, 0.40 }, -- Dry Soil
    [2] = { 0.26, 0.74, 0.36 }, -- Optimal Soil
    [3] = { 0.18, 0.72, 0.78 }, -- Moist Soil
    [4] = { 0.18, 0.46, 0.86 }, -- Sticky Soil
    [5] = { 0.24, 0.22, 0.68 }, -- Muddy / Saturated
}

local BAKE_BUDGET_SEC = 0.0045
local AUTO_REFRESH_MS = 30000
local OVERLAY_ALPHA = 0.72
local SPANS_ALPHA = 0.68

local function nowSec()
    if getTimeSec ~= nil then
        return getTimeSec()
    end
    return (g_time or 0) * 0.001
end

function RHM_MoistureMap.getPalette(layer)
    if layer == RHM_MoistureMap.LAYER_SOIL then
        return RHM_MoistureMap.SOIL_COLORS
    end
    return RHM_MoistureMap.CROP_COLORS
end

function RHM_MoistureMap.getTierColor(layer, tier)
    local palette = RHM_MoistureMap.getPalette(layer)
    return palette[tier] or palette[1]
end

function RHM_MoistureMap.new()
    local self = setmetatable({}, RHM_MoistureMap_mt)

    self.activeLayer = RHM_MoistureMap.LAYER_CROP
    self.isInitialized = false

    self.terrainSize = 2048
    self.terrainNode = nil
    self.gridSize = 256
    self.cellSize = 8.0
    self.overlayRes = 1024

    -- Dedicated 3-channel BitVectorMap per layer so overlay state indices (1..5) map directly from channel 0
    self.cropBitVectorMap = nil
    self.soilBitVectorMap = nil
    self.cropModifier = nil
    self.soilModifier = nil
    self.overlayHandle = nil

    -- Direct 2D pixel overlay for zero-allocation RLE span fallback
    self.spanOverlay = nil
    self.spanOverlayId = nil

    -- Static per-cell site metric cache (indexed 1..gridSize*gridSize; populated lazily for field cells)
    self.cellRelief = {}
    self.cellNorthSlope = {}
    self.cellFieldBias = {}
    self.cellSoilType = {}
    self.cellSpotNoise = {}

    -- Reusable per-row scratch buffers for RLE writing
    self._cropRow = {}
    self._soilRow = {}
    self._fruitInfoCache = {}

    -- Reusable flat numeric RLE span buffers: { ix0, ix1, iz, tier, ... }
    self._cropSpans = {}
    self._cropSpanCount = 0
    self._soilSpans = {}
    self._soilSpanCount = 0

    -- Bake & GPU generation pipeline state
    self.isBaking = false
    self.bakeRow = 0
    self.hasBakedOnce = false
    self.lastBakeTimeMs = -1

    self.lastBakedStraw = -1.0
    self.lastBakedGrain = -1.0
    self.lastBakedSoil = -1.0

    self.isOverlayGenerating = false
    self.isOverlayReady = false
    self.pendingOverlayLayer = nil
    self.builtOverlayLayer = nil

    -- Verification & diagnostics
    self.renderMode = "auto" -- "auto", "overlay", or "spans"
    self.bitVectorCropVerified = false
    self.bitVectorSoilVerified = false
    self._sampleCropIx = nil
    self._sampleCropIz = nil
    self._sampleCropTier = 0
    self._sampleSoilIx = nil
    self._sampleSoilIz = nil
    self._sampleSoilTier = 0

    self._bakeFieldCells = 0
    self._bakeCropCells = 0
    self._bakeSoilCells = 0
    self._loggedFirstBake = false

    self._lastDrawCalls = 0
    self._lastMapX = 0
    self._lastMapY = 0
    self._lastMapW = 0
    self._lastMapH = 0

    self._consoleCmdRegistered = false
    if addConsoleCommand ~= nil then
        addConsoleCommand("rhmMapMode", "Inspect or switch Moisture Heatmap renderer [auto|overlay|spans]", "consoleCommandMapMode", self)
        self._consoleCmdRegistered = true
    end

    return self
end

function RHM_MoistureMap:delete()
    if self._consoleCmdRegistered and removeConsoleCommand ~= nil then
        removeConsoleCommand("rhmMapMode")
        self._consoleCmdRegistered = false
    end

    if self.overlayHandle ~= nil then
        if resetDensityMapVisualizationOverlay ~= nil then
            resetDensityMapVisualizationOverlay(self.overlayHandle)
        end
        delete(self.overlayHandle)
        self.overlayHandle = nil
    end

    if self.spanOverlay ~= nil then
        if self.spanOverlay.delete ~= nil then
            self.spanOverlay:delete()
        end
        self.spanOverlay = nil
        self.spanOverlayId = nil
    end

    if self.cropBitVectorMap ~= nil then
        delete(self.cropBitVectorMap)
        self.cropBitVectorMap = nil
    end
    if self.soilBitVectorMap ~= nil then
        delete(self.soilBitVectorMap)
        self.soilBitVectorMap = nil
    end

    self.cropModifier = nil
    self.soilModifier = nil

    self.cellRelief = {}
    self.cellNorthSlope = {}
    self.cellFieldBias = {}
    self.cellSoilType = {}
    self.cellSpotNoise = {}
    self._cropRow = {}
    self._soilRow = {}
    self._cropSpans = {}
    self._soilSpans = {}
    self._cropSpanCount = 0
    self._soilSpanCount = 0
    self._fruitInfoCache = {}

    self.isInitialized = false
    self.isBaking = false
    self.hasBakedOnce = false
    self.isOverlayGenerating = false
    self.isOverlayReady = false
    self.pendingOverlayLayer = nil
    self.builtOverlayLayer = nil
    self.bitVectorCropVerified = false
    self.bitVectorSoilVerified = false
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
    if terrainNode == nil or createBitVectorMap == nil or loadBitVectorMapNew == nil
        or DensityMapModifier == nil or createDensityMapVisualizationOverlay == nil then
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

    -- Unified 256x256 BitVectorMap grid (4m on 1x, 8m on 2x, 16m on 4x, 32m on 16x) for crisp field borders
    self.gridSize = 256
    self.cellSize = self.terrainSize / self.gridSize
    self._bakeFieldCells = 0
    self._bakeCropCells = 0
    self._bakeSoilCells = 0

    -- Adaptive GPU visualization texture resolution scaled to hardware profile & map size
    local perfClass = (Utils and Utils.getPerformanceClassId) and Utils.getPerformanceClassId() or 2
    if GS_PROFILE_LOW ~= nil and perfClass <= GS_PROFILE_LOW then
        self.overlayRes = 512
    elseif GS_PROFILE_HIGH ~= nil and perfClass >= GS_PROFILE_HIGH and terrainSize >= 4096 then
        self.overlayRes = 2048
    else
        self.overlayRes = 1024
    end

    self.cropBitVectorMap = createBitVectorMap("rhmMoistureCropMap")
    loadBitVectorMapNew(self.cropBitVectorMap, self.gridSize, self.gridSize, 3, false)

    self.soilBitVectorMap = createBitVectorMap("rhmMoistureSoilMap")
    loadBitVectorMapNew(self.soilBitVectorMap, self.gridSize, self.gridSize, 3, false)

    self.cropModifier = DensityMapModifier.new(self.cropBitVectorMap, 0, 3, terrainNode)
    self.soilModifier = DensityMapModifier.new(self.soilBitVectorMap, 0, 3, terrainNode)
    self.overlayHandle = createDensityMapVisualizationOverlay("rhmMoistureOverlay", self.overlayRes, self.overlayRes)

    if Overlay ~= nil and self.spanOverlay == nil then
        self.spanOverlay = Overlay.new("dataS/menu/base/graph_pixel.png", 0, 0, 1, 1)
        if self.spanOverlay ~= nil and self.spanOverlay.overlayId ~= nil and self.spanOverlay.overlayId ~= 0 then
            self.spanOverlayId = self.spanOverlay.overlayId
        end
    end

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
    return math.max(0.0, math.min(1.0, self.bakeRow / self.gridSize))
end

function RHM_MoistureMap:getQualitativeConditionKey()
    local sys = self:getMoistureSystem()
    if sys == nil then
        return "rhm_map_cond_dry"
    end
    if sys.lastIsRaining or (sys.lastPrecipIntensity or 0) > 0.03 then
        return "rhm_map_cond_rain"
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
    return "rhm_map_cond_dry"
end

local function classifyCropTier(primaryPct, limitPct)
    local delta = (primaryPct or 0.0) - (limitPct or 14.5)
    if delta <= -1.2 then
        return 1
    elseif delta <= 0.3 then
        return 2
    elseif delta <= 2.2 then
        return 3
    elseif delta <= 4.5 then
        return 4
    end
    return 5
end

local function classifySoilTier(soilPct)
    local m = soilPct or 18.0
    if m < 16.0 then
        return 1
    elseif m < 23.0 then
        return 2
    elseif m < 26.5 then
        return 3
    elseif m < 30.0 then
        return 4
    end
    return 5
end

function RHM_MoistureMap:resolveStandingCropName(fruitIdx, growthState)
    if fruitIdx == nil or fruitIdx <= 0 or (FruitType ~= nil and fruitIdx == FruitType.UNKNOWN) then
        return nil
    end
    if growthState == nil or growthState <= 0 then
        return nil
    end

    local cached = self._fruitInfoCache[fruitIdx]
    if cached == nil then
        local desc = (g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByIndex)
            and g_fruitTypeManager:getFruitTypeByIndex(fruitIdx) or nil
        if desc == nil then
            cached = false
        else
            local harvestSet = {}
            if desc.harvestTransitions ~= nil then
                for _, st in pairs(desc.harvestTransitions) do
                    harvestSet[st] = true
                end
            end
            cached = {
                name = desc.name,
                witheredState = desc.witheredState,
                harvestSet = harvestSet
            }
        end
        self._fruitInfoCache[fruitIdx] = cached
    end

    if not cached then
        return nil
    end
    if cached.witheredState ~= nil and growthState == cached.witheredState then
        return nil
    end
    if cached.harvestSet[growthState] then
        return nil
    end
    return cached.name
end

local function writeRowRLE(modifier, iz, rowVals, gridSize, halfSize, cellSize, coordType, spanBuf, spanCount)
    local z0 = -halfSize + (iz + 0.05) * cellSize
    local z1 = -halfSize + (iz + 0.95) * cellSize
    local spanStart = 0
    local spanVal = rowVals[1]

    for ix = 1, gridSize - 1 do
        local v = rowVals[ix + 1]
        if v ~= spanVal then
            if spanVal > 0 then
                local x0 = -halfSize + (spanStart + 0.05) * cellSize
                local x1 = -halfSize + (ix - 0.05) * cellSize
                if modifier ~= nil then
                    modifier:setParallelogramWorldCoords(x0, z0, x1, z0, x0, z1, coordType)
                    modifier:executeSet(spanVal)
                end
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
        local x0 = -halfSize + (spanStart + 0.05) * cellSize
        local x1 = -halfSize + (gridSize - 0.05) * cellSize
        if modifier ~= nil then
            modifier:setParallelogramWorldCoords(x0, z0, x1, z0, x0, z1, coordType)
            modifier:executeSet(spanVal)
        end
        local base = spanCount * 4
        spanBuf[base + 1] = spanStart
        spanBuf[base + 2] = gridSize
        spanBuf[base + 3] = iz
        spanBuf[base + 4] = spanVal
        spanCount = spanCount + 1
    end

    return spanCount
end

function RHM_MoistureMap:bakeRowStep(iz)
    local moistureSys = self:getMoistureSystem()
    if moistureSys == nil then
        return
    end

    local terrainNode = self.terrainNode or g_terrainNode or (g_currentMission and g_currentMission.terrainRootNode)
    local gridSize = self.gridSize
    local cellSize = self.cellSize
    local halfSize = self.terrainSize * 0.5
    local wzCenter = -halfSize + (iz + 0.5) * cellSize
    local baseRowIdx = iz * gridSize

    local getField = FSDensityMapUtil and FSDensityMapUtil.getFieldDataAtWorldPosition
    local getIsField = FSDensityMapUtil and FSDensityMapUtil.getIsFieldAtWorldPos
    local getFruit = FSDensityMapUtil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos
    local getHeight = (terrainNode ~= nil and getTerrainHeightAtWorldPos ~= nil) and getTerrainHeightAtWorldPos or nil
    local coordType = DensityCoordType and DensityCoordType.POINT_POINT_POINT or 0

    local cropRow = self._cropRow
    local soilRow = self._soilRow

    for ix = 0, gridSize - 1 do
        local wxCenter = -halfSize + (ix + 0.5) * cellSize
        local wy = (getHeight ~= nil) and (getHeight(terrainNode, wxCenter, 0, wzCenter) or 0) or 0
        local onField = (getField ~= nil and getField(wxCenter, wy, wzCenter) == true)
        if not onField and getIsField ~= nil then
            onField = (getIsField(wxCenter, wzCenter) == true)
        end

        local cropName = nil
        if getFruit ~= nil then
            local fruitIdx, growthState = getFruit(wxCenter, wzCenter)
            cropName = self:resolveStandingCropName(fruitIdx, growthState)
        end

        if not onField and cropName ~= nil then
            onField = true
        end

        if not onField then
            cropRow[ix + 1] = 0
            soilRow[ix + 1] = 0
        else
            self._bakeFieldCells = self._bakeFieldCells + 1
            local cacheIdx = baseRowIdx + ix + 1
            local relief = self.cellRelief[cacheIdx]
            local northSlope, fieldBias, soilTypeIdx, spotNoise
            if relief == nil then
                relief, northSlope, fieldBias, soilTypeIdx, spotNoise = moistureSys:computeSiteMetrics(wxCenter, wzCenter)
                self.cellRelief[cacheIdx] = relief
                self.cellNorthSlope[cacheIdx] = northSlope
                self.cellFieldBias[cacheIdx] = fieldBias
                self.cellSoilType[cacheIdx] = soilTypeIdx
                self.cellSpotNoise[cacheIdx] = spotNoise
            else
                northSlope = self.cellNorthSlope[cacheIdx]
                fieldBias = self.cellFieldBias[cacheIdx]
                soilTypeIdx = self.cellSoilType[cacheIdx]
                spotNoise = self.cellSpotNoise[cacheIdx]
            end

            local primaryPct, limitPct, soilPct = moistureSys:evaluateMapSample(
                relief, northSlope, fieldBias, soilTypeIdx, spotNoise, cropName or "WHEAT"
            )

            local soilTier = classifySoilTier(soilPct)
            soilRow[ix + 1] = soilTier
            self._bakeSoilCells = self._bakeSoilCells + 1
            if self._sampleSoilIx == nil then
                self._sampleSoilIx = ix
                self._sampleSoilIz = iz
                self._sampleSoilTier = soilTier
            end

            if cropName ~= nil then
                local cropTier = classifyCropTier(primaryPct, limitPct)
                cropRow[ix + 1] = cropTier
                self._bakeCropCells = self._bakeCropCells + 1
                if self._sampleCropIx == nil then
                    self._sampleCropIx = ix
                    self._sampleCropIz = iz
                    self._sampleCropTier = cropTier
                end
            else
                cropRow[ix + 1] = 0
            end
        end
    end

    self._cropSpanCount = writeRowRLE(self.cropModifier, iz, cropRow, gridSize, halfSize, cellSize, coordType, self._cropSpans, self._cropSpanCount)
    self._soilSpanCount = writeRowRLE(self.soilModifier, iz, soilRow, gridSize, halfSize, cellSize, coordType, self._soilSpans, self._soilSpanCount)
end

function RHM_MoistureMap:verifyBitVectorWrites()
    self.bitVectorCropVerified = false
    self.bitVectorSoilVerified = false

    if getBitVectorMapPoint == nil then
        return
    end

    if self.cropBitVectorMap ~= nil and self._sampleCropIx ~= nil then
        local v1 = getBitVectorMapPoint(self.cropBitVectorMap, self._sampleCropIx, self._sampleCropIz, 0, 3) or 0
        local v2 = getBitVectorMapPoint(self.cropBitVectorMap, self._sampleCropIx, self.gridSize - 1 - self._sampleCropIz, 0, 3) or 0
        self.bitVectorCropVerified = (v1 > 0 or v2 > 0)
    end

    if self.soilBitVectorMap ~= nil and self._sampleSoilIx ~= nil then
        local v1 = getBitVectorMapPoint(self.soilBitVectorMap, self._sampleSoilIx, self._sampleSoilIz, 0, 3) or 0
        local v2 = getBitVectorMapPoint(self.soilBitVectorMap, self._sampleSoilIx, self.gridSize - 1 - self._sampleSoilIz, 0, 3) or 0
        self.bitVectorSoilVerified = (v1 > 0 or v2 > 0)
    end
end

function RHM_MoistureMap:triggerOverlayBuild(layer)
    if not self:ensureInitialized() or self.overlayHandle == nil then
        return
    end

    local targetLayer = (layer == RHM_MoistureMap.LAYER_SOIL) and RHM_MoistureMap.LAYER_SOIL or RHM_MoistureMap.LAYER_CROP
    local targetMap = (targetLayer == RHM_MoistureMap.LAYER_SOIL) and self.soilBitVectorMap or self.cropBitVectorMap
    if targetMap == nil then
        return
    end

    local palette = RHM_MoistureMap.getPalette(targetLayer)
    local numCh = (getBitVectorMapNumChannels ~= nil) and getBitVectorMapNumChannels(targetMap) or 3

    resetDensityMapVisualizationOverlay(self.overlayHandle)
    setOverlayColor(self.overlayHandle, 1, 1, 1, OVERLAY_ALPHA)
    for tier = 1, 5 do
        local col = palette[tier]
        setDensityMapVisualizationOverlayStateColor(
            self.overlayHandle, targetMap, 0, 0, 0, numCh, tier, col[1], col[2], col[3]
        )
    end
    generateDensityMapVisualizationOverlay(self.overlayHandle)

    self.pendingOverlayLayer = targetLayer
    if getIsDensityMapVisualizationOverlayReady(self.overlayHandle) then
        self.isOverlayGenerating = false
        self.isOverlayReady = true
        self.builtOverlayLayer = targetLayer
        self.pendingOverlayLayer = nil
    else
        self.isOverlayGenerating = true
    end
end

function RHM_MoistureMap:startBake()
    if not self:ensureInitialized() then
        return
    end
    self.isBaking = true
    self.bakeRow = 0
    self.isOverlayGenerating = false
    self._bakeFieldCells = 0
    self._bakeCropCells = 0
    self._bakeSoilCells = 0
    self._cropSpanCount = 0
    self._soilSpanCount = 0
    self._sampleCropIx = nil
    self._sampleCropIz = nil
    self._sampleCropTier = 0
    self._sampleSoilIx = nil
    self._sampleSoilIz = nil
    self._sampleSoilTier = 0
    self.bitVectorCropVerified = false
    self.bitVectorSoilVerified = false

    local half = self.terrainSize * 0.5
    local coordType = DensityCoordType and DensityCoordType.POINT_POINT_POINT or 0
    if self.cropModifier ~= nil then
        self.cropModifier:setParallelogramWorldCoords(-half, -half, half, -half, -half, half, coordType)
        self.cropModifier:executeSet(0)
    end
    if self.soilModifier ~= nil then
        self.soilModifier:setParallelogramWorldCoords(-half, -half, half, -half, -half, half, coordType)
        self.soilModifier:executeSet(0)
    end
end

function RHM_MoistureMap:ensureUpToDate(layer, forceRebuild)
    local targetLayer = (layer == RHM_MoistureMap.LAYER_SOIL) and RHM_MoistureMap.LAYER_SOIL or RHM_MoistureMap.LAYER_CROP
    self.activeLayer = targetLayer

    if not self:isMoistureEnabled() then
        return
    end
    if not self:ensureInitialized() then
        return
    end

    local sys = self:getMoistureSystem()
    local straw = sys and sys.strawWetness or 0.0
    local grain = sys and sys.cropRainRetention or 0.0
    local soil = sys and sys.soilWetness or 0.0
    local curTime = g_time or 0

    local stale = (not self.hasBakedOnce)
        or (forceRebuild == true)
        or (math.abs(straw - self.lastBakedStraw) >= 0.03)
        or (math.abs(grain - self.lastBakedGrain) >= 0.025)
        or (math.abs(soil - self.lastBakedSoil) >= 0.02)
        or ((curTime - (self.lastBakeTimeMs or -1)) >= AUTO_REFRESH_MS)

    if stale then
        if not self.isBaking or forceRebuild == true then
            self:startBake()
        end
    elseif (not self.isBaking) and (self.builtOverlayLayer ~= targetLayer or not self.isOverlayReady) and (not self.isOverlayGenerating or self.pendingOverlayLayer ~= targetLayer) then
        self:triggerOverlayBuild(targetLayer)
    end
end

function RHM_MoistureMap:update(dt)
    if not self.isInitialized then
        return
    end

    if self.isBaking then
        local tStart = nowSec()
        local rowsThisFrame = 0
        while self.bakeRow < self.gridSize do
            self:bakeRowStep(self.bakeRow)
            self.bakeRow = self.bakeRow + 1
            rowsThisFrame = rowsThisFrame + 1
            if rowsThisFrame >= 4 and (nowSec() - tStart) >= BAKE_BUDGET_SEC then
                break
            end
        end

        if self.bakeRow >= self.gridSize then
            self.isBaking = false
            self.hasBakedOnce = true
            self.lastBakeTimeMs = g_time or 0
            local sys = self:getMoistureSystem()
            self.lastBakedStraw = sys and sys.strawWetness or 0.0
            self.lastBakedGrain = sys and sys.cropRainRetention or 0.0
            self.lastBakedSoil = sys and sys.soilWetness or 0.0

            self:verifyBitVectorWrites()
            self:triggerOverlayBuild(self.activeLayer)

            local msg = string.format(
                "RHM [MoistureMap]: Baked %dx%d terrain=%.0f (fields=%d crops=%d soil=%d cropSpans=%d soilSpans=%d bvCrop=%s bvSoil=%s mode=%s)",
                self.gridSize, self.gridSize, self.terrainSize,
                self._bakeFieldCells, self._bakeCropCells, self._bakeSoilCells,
                self._cropSpanCount, self._soilSpanCount,
                tostring(self.bitVectorCropVerified), tostring(self.bitVectorSoilVerified),
                tostring(self.renderMode)
            )
            if not self._loggedFirstBake and Logging and Logging.info then
                self._loggedFirstBake = true
                Logging.info(msg)
            elseif rhm_log then
                rhm_log(msg)
            end
        end
    elseif self.isOverlayGenerating and self.overlayHandle ~= nil then
        if getIsDensityMapVisualizationOverlayReady(self.overlayHandle) then
            self.isOverlayGenerating = false
            self.isOverlayReady = true
            self.builtOverlayLayer = self.pendingOverlayLayer
            self.pendingOverlayLayer = nil
        end
    end
end

function RHM_MoistureMap:drawSpansOverlay(playX, playY, playW, playH, isSoil)
    local overlayId = self.spanOverlayId
    if overlayId == nil or overlayId == 0 or renderOverlay == nil or setOverlayColor == nil then
        return
    end

    local spanCount = isSoil and self._soilSpanCount or self._cropSpanCount
    if spanCount <= 0 then
        return
    end

    local spanBuf = isSoil and self._soilSpans or self._cropSpans
    local palette = isSoil and RHM_MoistureMap.SOIL_COLORS or RHM_MoistureMap.CROP_COLORS
    local invGrid = 1.0 / self.gridSize
    local padX = (g_pixelSizeX or 0.0005) * 0.5
    local padY = (g_pixelSizeY or 0.0005) * 0.5

    local lastTier = -1
    local count4 = spanCount * 4
    for base = 0, count4 - 1, 4 do
        local ix0 = spanBuf[base + 1]
        local ix1 = spanBuf[base + 2]
        local iz = spanBuf[base + 3]
        local tier = spanBuf[base + 4]

        local sx = playX + (ix0 * invGrid) * playW
        local sw = ((ix1 - ix0) * invGrid) * playW + padX
        local sy = playY + (1.0 - (iz + 1) * invGrid) * playH
        local sh = (invGrid * playH) + padY

        local sx2 = sx + sw
        local sy2 = sy + sh
        if sx2 > 0.0 and sx < 1.0 and sy2 > 0.0 and sy < 1.0 then
            local rx = (sx < 0.0) and 0.0 or sx
            local ry = (sy < 0.0) and 0.0 or sy
            local rx2 = (sx2 > 1.0) and 1.0 or sx2
            local ry2 = (sy2 > 1.0) and 1.0 or sy2
            if rx2 > rx and ry2 > ry then
                if tier ~= lastTier then
                    local col = palette[tier] or palette[1]
                    setOverlayColor(overlayId, col[1], col[2], col[3], SPANS_ALPHA)
                    lastTier = tier
                end
                renderOverlay(overlayId, rx, ry, rx2 - rx, ry2 - ry)
            end
        end
    end
end

function RHM_MoistureMap:drawOverlay(ingameMap)
    if not self:isMoistureEnabled() then
        return
    end
    if ingameMap == nil or ingameMap.fullScreenLayout == nil then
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

    local isSoil = (self.activeLayer == RHM_MoistureMap.LAYER_SOIL)
    local hasData
    if isSoil then
        hasData = (self._soilSpanCount > 0)
    else
        hasData = (self._cropSpanCount > 0)
    end
    if not hasData then
        return
    end

    local bvVerified
    if isSoil then
        bvVerified = self.bitVectorSoilVerified
    else
        bvVerified = self.bitVectorCropVerified
    end
    local canUseNative = (self.overlayHandle ~= nil) and self.isOverlayReady and (self.builtOverlayLayer == self.activeLayer) and bvVerified

    if self.renderMode == "overlay" then
        if self.overlayHandle ~= nil and self.isOverlayReady then
            setOverlayColor(self.overlayHandle, 1, 1, 1, OVERLAY_ALPHA)
            renderOverlay(self.overlayHandle, playX, playY, playW, playH)
        end
    elseif self.renderMode == "spans" or not canUseNative then
        self:drawSpansOverlay(playX, playY, playW, playH, isSoil)
    else
        setOverlayColor(self.overlayHandle, 1, 1, 1, OVERLAY_ALPHA)
        renderOverlay(self.overlayHandle, playX, playY, playW, playH)
    end
end

function RHM_MoistureMap:consoleCommandMapMode(modeArg)
    if modeArg ~= nil and modeArg ~= "" then
        local m = string.lower(tostring(modeArg))
        if m == "auto" or m == "overlay" or m == "spans" then
            self.renderMode = m
        else
            return "Usage: rhmMapMode [auto|overlay|spans]"
        end
    end

    return string.format(
        "RHM [MoistureMap] mode=%s init=%s terrain=%s(%.0fm) grid=%d fields=%d crops=%d soil=%d cropSpans=%d soilSpans=%d bvCrop=%s bvSoil=%s ovReady=%s built=%s draws=%d rect=(%.3f,%.3f,%.3f,%.3f)",
        tostring(self.renderMode),
        tostring(self.isInitialized),
        tostring(self.terrainNode),
        self.terrainSize or 0,
        self.gridSize or 0,
        self._bakeFieldCells or 0,
        self._bakeCropCells or 0,
        self._bakeSoilCells or 0,
        self._cropSpanCount or 0,
        self._soilSpanCount or 0,
        tostring(self.bitVectorCropVerified),
        tostring(self.bitVectorSoilVerified),
        tostring(self.isOverlayReady),
        tostring(self.builtOverlayLayer),
        self._lastDrawCalls or 0,
        self._lastMapX or 0,
        self._lastMapY or 0,
        self._lastMapW or 0,
        self._lastMapH or 0
    )
end
