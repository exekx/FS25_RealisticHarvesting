-- ============================================================================
-- RHM_MoistureMap.lua
-- Realistic Harvesting Mod - Informative 2-Layer Moisture Heatmap Engine (FS25)
-- ============================================================================
-- EN: Builds a field-clipped 24-step smooth-contour RLE heatmap representing:
--       1. Crop Moisture (standing field crops colored relative to crop limits)
--       2. Soil Moisture (subsurface arable-layer wetness across field terrain)
--     Designed to remain strictly qualitative (no exact % numbers on the map)
--     so handheld meters stay essential for field-level verification.
--     Supports all map scales (1x / 2x / 4x / 8x / 16x) via adaptive grid
--     resolution, time-budgeted incremental baking, cached terrain metrics, and
--     zero-allocation 2D RLE span rendering.
-- UA: Будує теплову карту вологості з 24-ступеневим плавним градієнтом,
--     чітко обрізану по межах полів, із двома інформативними шарами:
--       1. Вологість культур (відносно безпечного порогу поточної культури)
--       2. Вологість ґрунту (підповерхнева вологість орного шару полів)
--     Карта не показує точних відсотків, зберігаючи цінність ручних вологомірів.
--     Адаптивно масштабується під будь-які карти (1x / 2x / 4x / 8x / 16x) з
--     лімітом часу на кадр, кешем рельєфу та без-алокаційним RLE-рендерингом.
-- ============================================================================

RHM_MoistureMap = {}
local RHM_MoistureMap_mt = Class(RHM_MoistureMap)

RHM_MoistureMap.LAYER_CROP = 1
RHM_MoistureMap.LAYER_SOIL = 2

RHM_MoistureMap.GRADIENT_STEPS = 24

-- 5 intuitive harvest-readiness color anchors (used for sidebar legend & gradient stops)
RHM_MoistureMap.CROP_COLORS = {
    [1] = { 0.16, 0.72, 0.32 }, -- Optimal / Dry
    [2] = { 0.56, 0.80, 0.18 }, -- Normal
    [3] = { 0.94, 0.76, 0.14 }, -- Damp
    [4] = { 0.90, 0.42, 0.14 }, -- Wet
    [5] = { 0.82, 0.18, 0.18 }, -- Too Wet / Critical
}

-- 5 soil hydrology color anchors (matching RHM_MoistureSystem soil states)
RHM_MoistureMap.SOIL_COLORS = {
    [1] = { 0.84, 0.72, 0.40 }, -- Dry Soil
    [2] = { 0.26, 0.74, 0.36 }, -- Optimal Soil
    [3] = { 0.18, 0.72, 0.78 }, -- Moist Soil
    [4] = { 0.18, 0.46, 0.86 }, -- Sticky Soil
    [5] = { 0.24, 0.22, 0.68 }, -- Muddy / Saturated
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

local BAKE_BUDGET_SEC = 0.006
local AUTO_REFRESH_MS = 30000
local OVERLAY_ALPHA = 0.85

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
    self.gridSize = 320
    self.cellSize = 6.4

    -- Direct 2D pixel overlay for zero-allocation seamless RLE span rendering
    self.spanOverlay = nil
    self.spanOverlayId = nil

    -- Static per-cell site metric cache (indexed 1..gridSize*gridSize; populated lazily for field cells)
    self.cellRelief = {}
    self.cellNorthSlope = {}
    self.cellFieldBias = {}
    self.cellSoilType = {}
    self.cellSpotNoise = {}

    -- Reusable per-row scratch buffers for RLE span compression
    self._cropRow = {}
    self._soilRow = {}
    self._fruitInfoCache = {}

    -- Reusable flat numeric RLE span buffers: { ix0, ix1, iz, level, ... }
    self._cropSpans = {}
    self._cropSpanCount = 0
    self._soilSpans = {}
    self._soilSpanCount = 0

    -- Incremental bake state
    self.isBaking = false
    self.bakeRow = 0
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

    self._consoleCmdRegistered = false
    if addConsoleCommand ~= nil then
        addConsoleCommand("rhmMapMode", "Inspect Moisture Heatmap diagnostics or force rebake [rebuild]", "consoleCommandMapMode", self)
        self._consoleCmdRegistered = true
    end

    return self
end

function RHM_MoistureMap:delete()
    if self._consoleCmdRegistered and removeConsoleCommand ~= nil then
        removeConsoleCommand("rhmMapMode")
        self._consoleCmdRegistered = false
    end

    if self.spanOverlay ~= nil then
        if self.spanOverlay.delete ~= nil then
            self.spanOverlay:delete()
        end
        self.spanOverlay = nil
        self.spanOverlayId = nil
    end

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

    -- Crisp adaptive resolution (3.2m on 1x, 6.4m on 2x, 16m on 4x, 32m on 16x)
    self.gridSize = (terrainSize <= 2048) and 320 or 256
    self.cellSize = self.terrainSize / self.gridSize
    self._bakeFieldCells = 0
    self._bakeCropCells = 0
    self._bakeSoilCells = 0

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

local function classifyCropLevel(primaryPct, limitPct)
    local delta = (primaryPct or 0.0) - (limitPct or 14.5)
    local norm = (delta + 2.4) / 8.0
    if norm < 0.0 then
        norm = 0.0
    elseif norm > 1.0 then
        norm = 1.0
    end
    return math.floor(norm * (RHM_MoistureMap.GRADIENT_STEPS - 1) + 0.5) + 1
end

local function classifySoilLevel(soilPct)
    local m = soilPct or 18.0
    local norm = (m - 13.0) / 20.0
    if norm < 0.0 then
        norm = 0.0
    elseif norm > 1.0 then
        norm = 1.0
    end
    return math.floor(norm * (RHM_MoistureMap.GRADIENT_STEPS - 1) + 0.5) + 1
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

    local cropRow = self._cropRow
    local soilRow = self._soilRow

    for ix = 0, gridSize - 1 do
        local wxCenter = -halfSize + (ix + 0.5) * cellSize
        local wy = (getHeight ~= nil) and (getHeight(terrainNode, wxCenter, 0, wzCenter) or 0) or 0
        local onField = (getField ~= nil and getField(wxCenter, wy, wzCenter) == true)
        if not onField and getIsField ~= nil then
            onField = (getIsField(wxCenter, wzCenter) == true)
        end

        if not onField then
            -- Strict field-only clipping: exclude roads, yard, and wild meadow outside arable fields
            cropRow[ix + 1] = 0
            soilRow[ix + 1] = 0
        else
            self._bakeFieldCells = self._bakeFieldCells + 1

            local cropName = nil
            if getFruit ~= nil then
                local fruitIdx, growthState = getFruit(wxCenter, wzCenter)
                cropName = self:resolveStandingCropName(fruitIdx, growthState)
            end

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

            soilRow[ix + 1] = classifySoilLevel(soilPct)
            self._bakeSoilCells = self._bakeSoilCells + 1

            if cropName ~= nil then
                cropRow[ix + 1] = classifyCropLevel(primaryPct, limitPct)
                self._bakeCropCells = self._bakeCropCells + 1
            else
                cropRow[ix + 1] = 0
            end
        end
    end

    self._cropSpanCount = recordRowSpansRLE(iz, cropRow, gridSize, self._cropSpans, self._cropSpanCount)
    self._soilSpanCount = recordRowSpansRLE(iz, soilRow, gridSize, self._soilSpans, self._soilSpanCount)
end

function RHM_MoistureMap:startBake()
    if not self:ensureInitialized() then
        return
    end
    self.isBaking = true
    self.bakeRow = 0
    self._bakeFieldCells = 0
    self._bakeCropCells = 0
    self._bakeSoilCells = 0
    self._cropSpanCount = 0
    self._soilSpanCount = 0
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
    end
end

function RHM_MoistureMap:update(dt)
    if not self.isInitialized or not self.isBaking then
        return
    end

    local tStart = nowSec()
    local rowsThisFrame = 0
    while self.bakeRow < self.gridSize do
        self:bakeRowStep(self.bakeRow)
        self.bakeRow = self.bakeRow + 1
        rowsThisFrame = rowsThisFrame + 1
        if rowsThisFrame >= 6 and (nowSec() - tStart) >= BAKE_BUDGET_SEC then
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

        local msg = string.format(
            "RHM [MoistureMap]: Baked %dx%d terrain=%.0f (fields=%d crops=%d soil=%d cropSpans=%d soilSpans=%d)",
            self.gridSize, self.gridSize, self.terrainSize,
            self._bakeFieldCells, self._bakeCropCells, self._bakeSoilCells,
            self._cropSpanCount, self._soilSpanCount
        )
        if not self._loggedFirstBake and Logging and Logging.info then
            self._loggedFirstBake = true
            Logging.info(msg)
        elseif rhm_log then
            rhm_log(msg)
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

    local overlayId = self.spanOverlayId
    if overlayId == nil or overlayId == 0 or renderOverlay == nil or setOverlayColor == nil then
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
    local spanCount = isSoil and self._soilSpanCount or self._cropSpanCount
    if spanCount <= 0 then
        return
    end

    local spanBuf = isSoil and self._soilSpans or self._cropSpans
    local palette = isSoil and RHM_MoistureMap.SOIL_GRADIENT or RHM_MoistureMap.CROP_GRADIENT
    local invGrid = 1.0 / self.gridSize
    local padX = (g_pixelSizeX or 0.00052) * 1.15
    local padY = (g_pixelSizeY or 0.00093) * 1.15

    local lastLevel = -1
    local count4 = spanCount * 4
    for base = 0, count4 - 1, 4 do
        local ix0 = spanBuf[base + 1]
        local ix1 = spanBuf[base + 2]
        local iz = spanBuf[base + 3]
        local level = spanBuf[base + 4]

        local sx = playX + (ix0 * invGrid) * playW
        local sx2 = playX + (ix1 * invGrid) * playW + padX
        local sy = playY + (1.0 - (iz + 1) * invGrid) * playH
        local sy2 = playY + (1.0 - iz * invGrid) * playH + padY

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
        self:ensureUpToDate(self.activeLayer, true)
    end

    return string.format(
        "RHM [MoistureMap] init=%s baking=%s terrain=%s(%.0fm) grid=%d fields=%d crops=%d soil=%d cropSpans=%d soilSpans=%d draws=%d rect=(%.3f,%.3f,%.3f,%.3f)",
        tostring(self.isInitialized),
        tostring(self.isBaking),
        tostring(self.terrainNode),
        self.terrainSize or 0,
        self.gridSize or 0,
        self._bakeFieldCells or 0,
        self._bakeCropCells or 0,
        self._bakeSoilCells or 0,
        self._cropSpanCount or 0,
        self._soilSpanCount or 0,
        self._lastDrawCalls or 0,
        self._lastMapX or 0,
        self._lastMapY or 0,
        self._lastMapW or 0,
        self._lastMapH or 0
    )
end
