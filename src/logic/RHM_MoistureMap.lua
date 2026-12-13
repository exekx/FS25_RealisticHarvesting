-- ============================================================================
-- RHM_MoistureMap.lua
-- Realistic Harvesting Mod - Informative 2-Layer Moisture Heatmap Engine (FS25)
-- ============================================================================
-- EN: Builds a native BitVectorMap + DensityMapVisualizationOverlay heatmap
--     representing:
--       1. Crop Moisture (standing field crops colored relative to crop limits)
--       2. Soil Moisture (subsurface arable-layer wetness across field terrain)
--     Designed to remain strictly qualitative (no exact % numbers on the map)
--     so handheld meters stay essential for field-level verification.
--     Supports all map scales (1x / 2x / 4x / 8x / 16x) via adaptive grid/overlay
--     resolution, time-budgeted incremental baking, cached terrain metrics, and
--     horizontal RLE span writes.
-- UA: Будує нативну теплову карту BitVectorMap + DensityMapVisualizationOverlay
--     із двома інформативними шарами:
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
    self.gridSize = 128
    self.cellSize = 16.0
    self.overlayRes = 1024

    self.bitVectorMap = nil
    self.cropModifier = nil
    self.soilModifier = nil
    self.overlayHandle = nil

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

    return self
end

function RHM_MoistureMap:delete()
    if self.overlayHandle ~= nil then
        if resetDensityMapVisualizationOverlay ~= nil then
            resetDensityMapVisualizationOverlay(self.overlayHandle)
        end
        delete(self.overlayHandle)
        self.overlayHandle = nil
    end
    if self.bitVectorMap ~= nil then
        delete(self.bitVectorMap)
        self.bitVectorMap = nil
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
    self._fruitInfoCache = {}

    self.isInitialized = false
    self.isBaking = false
    self.hasBakedOnce = false
    self.isOverlayGenerating = false
    self.isOverlayReady = false
    self.pendingOverlayLayer = nil
    self.builtOverlayLayer = nil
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

    local terrainNode = (g_currentMission and g_currentMission.terrainRootNode) or g_terrainNode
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

    -- Adaptive BitVectorMap resolution: 128 for 1x/2x (<=2km), 256 for 4x/8x/16x (>2km)
    self.gridSize = (terrainSize > 2048) and 256 or 128
    self.cellSize = self.terrainSize / self.gridSize

    -- Adaptive GPU visualization texture resolution scaled to hardware profile & map size
    local perfClass = (Utils and Utils.getPerformanceClassId) and Utils.getPerformanceClassId() or 2
    if GS_PROFILE_LOW ~= nil and perfClass <= GS_PROFILE_LOW then
        self.overlayRes = 512
    elseif GS_PROFILE_HIGH ~= nil and perfClass >= GS_PROFILE_HIGH and terrainSize >= 4096 then
        self.overlayRes = 2048
    else
        self.overlayRes = 1024
    end

    self.bitVectorMap = createBitVectorMap("rhmMoistureMap")
    loadBitVectorMapNew(self.bitVectorMap, self.gridSize, self.gridSize, 6, false)

    self.cropModifier = DensityMapModifier.new(self.bitVectorMap, 0, 3, terrainNode)
    self.soilModifier = DensityMapModifier.new(self.bitVectorMap, 3, 3, terrainNode)
    self.overlayHandle = createDensityMapVisualizationOverlay("rhmMoistureOverlay", self.overlayRes, self.overlayRes)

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

local function writeRowRLE(modifier, iz, rowVals, gridSize, halfSize, cellSize, coordType)
    local z0 = -halfSize + (iz + 0.05) * cellSize
    local z1 = -halfSize + (iz + 0.95) * cellSize
    local spanStart = 0
    local spanVal = rowVals[1]

    for ix = 1, gridSize - 1 do
        local v = rowVals[ix + 1]
        if v ~= spanVal then
            local x0 = -halfSize + (spanStart + 0.05) * cellSize
            local x1 = -halfSize + (ix - 0.05) * cellSize
            modifier:setParallelogramWorldCoords(x0, z0, x1, z0, x0, z1, coordType)
            modifier:executeSet(spanVal)
            spanStart = ix
            spanVal = v
        end
    end

    local x0 = -halfSize + (spanStart + 0.05) * cellSize
    local x1 = -halfSize + (gridSize - 0.05) * cellSize
    modifier:setParallelogramWorldCoords(x0, z0, x1, z0, x0, z1, coordType)
    modifier:executeSet(spanVal)
end

function RHM_MoistureMap:bakeRowStep(iz)
    local moistureSys = self:getMoistureSystem()
    if moistureSys == nil then
        return
    end

    local gridSize = self.gridSize
    local cellSize = self.cellSize
    local halfSize = self.terrainSize * 0.5
    local diagOffset = cellSize * 0.35
    local wzCenter = -halfSize + (iz + 0.5) * cellSize
    local baseRowIdx = iz * gridSize

    local getField = FSDensityMapUtil and FSDensityMapUtil.getFieldDataAtWorldPosition
    local getFruit = FSDensityMapUtil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos
    local coordType = DensityCoordType and DensityCoordType.POINT_POINT_POINT or 0

    local cropRow = self._cropRow
    local soilRow = self._soilRow

    for ix = 0, gridSize - 1 do
        local wxCenter = -halfSize + (ix + 0.5) * cellSize
        local sampleX, sampleZ = wxCenter, wzCenter
        local onField = false

        if getField ~= nil then
            if getField(sampleX, 0, sampleZ) == true then
                onField = true
            else
                local px1, pz1 = wxCenter - diagOffset, wzCenter - diagOffset
                if getField(px1, 0, pz1) == true then
                    sampleX, sampleZ = px1, pz1
                    onField = true
                else
                    local px2, pz2 = wxCenter + diagOffset, wzCenter + diagOffset
                    if getField(px2, 0, pz2) == true then
                        sampleX, sampleZ = px2, pz2
                        onField = true
                    end
                end
            end
        end

        if not onField then
            cropRow[ix + 1] = 0
            soilRow[ix + 1] = 0
        else
            local cacheIdx = baseRowIdx + ix + 1
            local relief = self.cellRelief[cacheIdx]
            local northSlope, fieldBias, soilTypeIdx, spotNoise
            if relief == nil then
                relief, northSlope, fieldBias, soilTypeIdx, spotNoise = moistureSys:computeSiteMetrics(sampleX, sampleZ)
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

            local cropName = nil
            if getFruit ~= nil then
                local fruitIdx, growthState = getFruit(sampleX, sampleZ)
                cropName = self:resolveStandingCropName(fruitIdx, growthState)
            end

            local primaryPct, limitPct, soilPct = moistureSys:evaluateMapSample(
                relief, northSlope, fieldBias, soilTypeIdx, spotNoise, cropName or "WHEAT"
            )

            soilRow[ix + 1] = classifySoilTier(soilPct)
            if cropName ~= nil then
                cropRow[ix + 1] = classifyCropTier(primaryPct, limitPct)
            else
                cropRow[ix + 1] = 0
            end
        end
    end

    writeRowRLE(self.cropModifier, iz, cropRow, gridSize, halfSize, cellSize, coordType)
    writeRowRLE(self.soilModifier, iz, soilRow, gridSize, halfSize, cellSize, coordType)
end

function RHM_MoistureMap:triggerOverlayBuild(layer)
    if not self:ensureInitialized() or self.overlayHandle == nil or self.bitVectorMap == nil then
        return
    end

    local targetLayer = (layer == RHM_MoistureMap.LAYER_SOIL) and RHM_MoistureMap.LAYER_SOIL or RHM_MoistureMap.LAYER_CROP
    local firstChannel = (targetLayer == RHM_MoistureMap.LAYER_SOIL) and 3 or 0
    local palette = RHM_MoistureMap.getPalette(targetLayer)

    local maskMapId = 0
    local fieldMask = 0
    local fieldGroundSystem = g_currentMission and g_currentMission.fieldGroundSystem
    if fieldGroundSystem ~= nil and FieldDensityMap ~= nil and FieldDensityMap.GROUND_TYPE ~= nil then
        local gMapId, gFirst, gNum = fieldGroundSystem:getDensityMapData(FieldDensityMap.GROUND_TYPE)
        if gMapId ~= nil and gMapId ~= 0 and gFirst ~= nil and gNum ~= nil and bit32 ~= nil then
            maskMapId = gMapId
            fieldMask = bit32.lshift(bit32.lshift(1, gNum) - 1, gFirst)
        end
    end

    resetDensityMapVisualizationOverlay(self.overlayHandle)
    for tier = 1, 5 do
        local col = palette[tier]
        setDensityMapVisualizationOverlayStateColor(
            self.overlayHandle, self.bitVectorMap, maskMapId, fieldMask, firstChannel, 3, tier, col[1], col[2], col[3]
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
            if rowsThisFrame >= 2 and (nowSec() - tStart) >= BAKE_BUDGET_SEC then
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
            self:triggerOverlayBuild(self.activeLayer)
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

function RHM_MoistureMap:drawOverlay(ingameMap)
    if not self:isMoistureEnabled() or not self.isOverlayReady or self.overlayHandle == nil then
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

    setOverlayColor(self.overlayHandle, 1, 1, 1, 0.72)
    renderOverlay(
        self.overlayHandle,
        mapX + mapW * extOffX,
        mapY + mapH * extOffZ,
        mapW * extScale,
        mapH * extScale
    )
end
