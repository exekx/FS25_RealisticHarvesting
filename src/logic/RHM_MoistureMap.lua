-- ============================================================================
-- RHM_MoistureMap.lua
-- Realistic Harvesting Mod - Informative 2-Layer Moisture Heatmap Engine (FS25)
-- ============================================================================
-- EN: Builds a field-clipped 32-step smooth-contour RLE heatmap representing:
--       1. Surface Moisture (crop-independent dew, rain retention & microclimate)
--       2. Soil Moisture (subsurface arable-layer wetness across field terrain)
--     Uses direct FieldDensityMap.GROUND_TYPE bitmask queries (no static field
--     polygon spillover), 640x640 fine contours with 128x128 elevation/relief
--     caching, opaque centered RLE span rendering, and a zero-allocation world
--     cursor inspector for qualitative microclimate & moisture zone readouts.
-- UA: Будує теплову карту вологості з 32-ступеневим плавним градієнтом,
--     точно обрізану по пікселях орного ґрунту (FieldDensityMap.GROUND_TYPE),
--     на сітці 640x640 із кешем висот, рельєфу й схилів 128x128 та миттєвим
--     якісним інспектором під курсором миші/геймпада (без точних відсотків).
-- ============================================================================

RHM_MoistureMap = {}
local RHM_MoistureMap_mt = Class(RHM_MoistureMap)

RHM_MoistureMap.LAYER_CROP = 1
RHM_MoistureMap.LAYER_SURFACE = 1
RHM_MoistureMap.LAYER_SOIL = 2

RHM_MoistureMap.GRADIENT_STEPS = 32

-- 5 crisp landscape surface wetness color anchors (used for sidebar legend & 32-step gradient)
RHM_MoistureMap.CROP_COLORS = {
    [1] = { 0.24, 0.72, 0.30 }, -- Dry / Favorable
    [2] = { 0.62, 0.82, 0.16 }, -- Moderate
    [3] = { 0.96, 0.84, 0.12 }, -- Damp / Dew
    [4] = { 0.94, 0.48, 0.10 }, -- Wet
    [5] = { 0.82, 0.18, 0.16 }, -- Saturated
}

-- 5 soil hydrology color anchors (matching RHM_MoistureSystem soil states)
RHM_MoistureMap.SOIL_COLORS = {
    [1] = { 0.86, 0.74, 0.36 }, -- Dry Soil
    [2] = { 0.34, 0.76, 0.36 }, -- Optimal Soil
    [3] = { 0.16, 0.72, 0.76 }, -- Moist Soil
    [4] = { 0.18, 0.48, 0.86 }, -- Sticky Soil
    [5] = { 0.26, 0.22, 0.68 }, -- Muddy / Saturated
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

local BAKE_BUDGET_SEC = 0.008
local AUTO_REFRESH_MS = 30000
local OVERLAY_ALPHA = 1.0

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
    self.gridSize = 640
    self.cellSize = 3.2
    self.coarseSize = 128
    self.coarseCellSize = 16.0

    -- Direct FieldDensityMap.GROUND_TYPE bitmask handle (exact worked/field pixels)
    self.groundTypeMapId = nil
    self.groundTypeMask = nil

    -- Direct 2D pixel overlay for zero-allocation opaque seamless RLE span rendering
    self.spanOverlay = nil
    self.spanOverlayId = nil

    -- Static coarse (128x128) terrain relief, aspect, soil texture offset & height cache (populated lazily on field cells)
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
    self._cropSpans = {}
    self._soilSpans = {}
    self._cropSpanCount = 0
    self._soilSpanCount = 0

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

    -- High-res power-of-two grid (1.0m on 1x, 2.0m on 2x, 8.0m on 4x, 16.0m on 16x)
    self.gridSize = (terrainSize <= 2048) and 1024 or 512
    self.cellSize = self.terrainSize / self.gridSize
    self.coarseSize = 128
    self.coarseCellSize = self.terrainSize / self.coarseSize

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

function RHM_MoistureMap:getOrPopulateCoarseCell(moistureSys, cix, ciz)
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

        self._elevSum = self._elevSum + h0
        self._elevCount = self._elevCount + 1
        if self._minFieldY == nil or h0 < self._minFieldY then
            self._minFieldY = h0
        end
        if self._maxFieldY == nil or h0 > self._maxFieldY then
            self._maxFieldY = h0
        end
    else
        northSlope = self.coarseNorthSlope[cIdx]
        soilTex = self.coarseSoilTex[cIdx] or 0.0
        h0 = self.coarseHeight[cIdx] or 0.0
    end

    return relief, northSlope, soilTex, h0
end

function RHM_MoistureMap:sampleCoarseBilinear(moistureSys, wx, wz)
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

    local r00, ns00, st00, h00 = self:getOrPopulateCoarseCell(moistureSys, x0, z0)
    local r10, ns10, st10, h10 = self:getOrPopulateCoarseCell(moistureSys, x1, z0)
    local r01, ns01, st01, h01 = self:getOrPopulateCoarseCell(moistureSys, x0, z1)
    local r11, ns11, st11, h11 = self:getOrPopulateCoarseCell(moistureSys, x1, z1)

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

    local relief, northSlope, soilTex, h0 = self:sampleCoarseBilinear(moistureSys, wx, wz)
    local elevDelta = (self._elevCount >= 16) and clamp((self.meanFieldY - h0) / 12.0, -1.0, 1.0) or 0.0
    local spotNoise = moistureSys:sampleSpatialNoise(wx, wz)
    local surfaceIndex, soilPct = moistureSys:evaluateLandscapeMoisture(relief, northSlope, 0, spotNoise, elevDelta, soilTex)

    local microTag = RHM_MoistureSystem.classifyMicroTag(relief, northSlope)
    if microTag == "flat" and ((self._maxFieldY or 0.0) - (self._minFieldY or 0.0)) >= 2.5 then
        if elevDelta >= 0.25 then
            microTag = "lowland"
        elseif elevDelta <= -0.25 then
            microTag = "hilltop"
        end
    end

    local isSoil = ((layer or self.activeLayer) == RHM_MoistureMap.LAYER_SOIL)
    local level = isSoil and classifySoilLevel(soilPct) or classifySurfaceLevel(surfaceIndex)
    local tier = levelToTier(level)

    return true, microTag, tier, level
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

    local gridSize = self.gridSize
    local cellSize = self.cellSize
    local halfSize = self.terrainSize * 0.5
    local wzCenter = -halfSize + (iz + 0.5) * cellSize
    local hasMeanElev = (self._elevCount >= 16)
    local meanY = self.meanFieldY

    local cropRow = self._cropRow
    local soilRow = self._soilRow

    for ix = 0, gridSize - 1 do
        local wxCenter = -halfSize + (ix + 0.5) * cellSize
        if not isFieldGroundAt(self, wxCenter, wzCenter) then
            -- Strict worked field-ground clipping: exclude roads, yard, meadows & unworked polygon bleed
            cropRow[ix + 1] = 0
            soilRow[ix + 1] = 0
        else
            self._bakeFieldCells = self._bakeFieldCells + 1

            local relief, northSlope, soilTex, h0 = self:sampleCoarseBilinear(moistureSys, wxCenter, wzCenter)
            local elevDelta = hasMeanElev and clamp((meanY - h0) / 12.0, -1.0, 1.0) or 0.0
            local spotNoise = moistureSys:sampleSpatialNoise(wxCenter, wzCenter)
            local surfaceIndex, soilPct = moistureSys:evaluateLandscapeMoisture(relief, northSlope, 0, spotNoise, elevDelta, soilTex)

            cropRow[ix + 1] = classifySurfaceLevel(surfaceIndex)
            soilRow[ix + 1] = classifySoilLevel(soilPct)
            self._bakeCropCells = self._bakeCropCells + 1
            self._bakeSoilCells = self._bakeSoilCells + 1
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
        if rowsThisFrame >= 8 and (nowSec() - tStart) >= BAKE_BUDGET_SEC then
            break
        end
    end

    if self.bakeRow >= self.gridSize then
        if self._elevCount >= 16 then
            self.meanFieldY = self._elevSum / self._elevCount
            local elevSpan = (self._maxFieldY or 0.0) - (self._minFieldY or 0.0)
            if elevSpan >= 3.0 and not self._elevBakedOnce then
                self._elevBakedOnce = true
                self:startBake()
                return
            end
        end
        self._elevBakedOnce = true

        self.isBaking = false
        self.hasBakedOnce = true
        self.lastBakeTimeMs = g_time or 0
        local sys = self:getMoistureSystem()
        self.lastBakedStraw = sys and sys.strawWetness or 0.0
        self.lastBakedGrain = sys and sys.cropRainRetention or 0.0
        self.lastBakedSoil = sys and sys.soilWetness or 0.0

        local msg = string.format(
            "RHM [MoistureMap]: Baked %dx%d (coarse %dx%d) terrain=%.0f meanY=%.1f fields=%d surfSpans=%d soilSpans=%d",
            self.gridSize, self.gridSize, self.coarseSize, self.coarseSize, self.terrainSize,
            self.meanFieldY or 0.0, self._bakeFieldCells, self._cropSpanCount, self._soilSpanCount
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
        "RHM [MoistureMap] init=%s baking=%s terrain=%s(%.0fm) grid=%d coarse=%d meanY=%.1f span=%.1f fields=%d surfSpans=%d soilSpans=%d draws=%d rect=(%.3f,%.3f,%.3f,%.3f)",
        tostring(self.isInitialized),
        tostring(self.isBaking),
        tostring(self.terrainNode),
        self.terrainSize or 0,
        self.gridSize or 0,
        self.coarseSize or 0,
        self.meanFieldY or 0.0,
        (self._maxFieldY or 0.0) - (self._minFieldY or 0.0),
        self._bakeFieldCells or 0,
        self._cropSpanCount or 0,
        self._soilSpanCount or 0,
        self._lastDrawCalls or 0,
        self._lastMapX or 0,
        self._lastMapY or 0,
        self._lastMapW or 0,
        self._lastMapH or 0
    )
end
