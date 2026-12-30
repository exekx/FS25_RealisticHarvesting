-- EN: Scanned field boundaries/categories overlay baking & prewarming (LAYER_FIELDS),
--     extracted from RH_MoistureMap.
-- UA: Запікання та попередній прогрів шару меж і категорій полів (LAYER_FIELDS).

RH_FieldsOverlay = {}

local BAKE_BUDGET_SEC = 0.0045
local BG_BAKE_BUDGET_SEC = 0.0014
local nowSec = function() return RH_MoistureMap._nowSec() end
local resolveActiveFarmId = function() return RH_MoistureMap._resolveActiveFarmId() end

function RH_MoistureMap.getFieldCategory(comp)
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

function RH_MoistureMap:onFieldScanCompleted(scanner)
    self._fieldsBakedVersion = -1
    if self.activeLayer == RH_MoistureMap.LAYER_FIELDS or self.isInitialized then
        self:bakeFieldsFromScanner(scanner)
    end
end

function RH_MoistureMap:finalizeFieldsVisOverlays()
    if not self.useNativeOverlay or self.fieldsFillVisOverlay == nil or self.fieldsBorderVisOverlay == nil then
        return
    end
    resetDensityMapVisualizationOverlay(self.fieldsFillVisOverlay)
    resetDensityMapVisualizationOverlay(self.fieldsBorderVisOverlay)
    local presentCats = self._fieldsPresentCats
    for cat = 1, 4 do
        if presentCats == nil or presentCats[cat] == true then
            local fillCol = RH_MoistureMap.FIELD_COLORS[cat]
            local borderCol = RH_MoistureMap.FIELD_BORDER_COLORS[cat] or fillCol
            setDensityMapVisualizationOverlayStateColor(self.fieldsFillVisOverlay, self.fieldsBitMap, 0, 0, 0, 5, cat, fillCol[1], fillCol[2], fillCol[3])
            setDensityMapVisualizationOverlayStateColor(self.fieldsFillVisOverlay, self.fieldsBitMap, 0, 0, 0, 5, 4 + cat, fillCol[1], fillCol[2], fillCol[3])
            setDensityMapVisualizationOverlayStateColor(self.fieldsBorderVisOverlay, self.fieldsBitMap, 0, 0, 0, 5, 4 + cat, borderCol[1], borderCol[2], borderCol[3])
        end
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

function RH_MoistureMap:stepFieldsPass1Bake(unbudgeted)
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
    local ring = job.ring
    local inset = step * 0.05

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
                local isBorder = false
                if gx < ring or gx >= (gridDim - ring) or gz < ring or gz >= (gridDim - ring) then
                    isBorder = true
                else
                    for dz = -ring, ring do
                        local rOff = (gz + dz) * gridDim
                        for dx = -ring, ring do
                            if cellToComp[rOff + (gx + dx) + 1] ~= cid then
                                isBorder = true
                                break
                            end
                        end
                        if isBorder then
                            break
                        end
                    end
                end
                rowBuf[gx + 1] = isBorder and (4 + cat) or cat
            else
                rowBuf[gx + 1] = 0
            end
        end

        if anyInRow then
            if useNative then
                -- Inset slightly inside each grid cell so C++ parallelogram rasterization stays exact on all 4 sides
                local wz0 = -halfSize + gz * step + inset
                local wz1 = -halfSize + (gz + 1) * step - inset
                local spanStart = minGx
                local spanVal = rowBuf[minGx + 1]
                for ix = minGx + 1, maxGx do
                    local v = rowBuf[ix + 1]
                    if v ~= spanVal then
                        if spanVal > 0 then
                            local wx0 = -halfSize + spanStart * step + inset
                            local wx1 = -halfSize + ix * step - inset
                            self.fieldsModifier:setParallelogramWorldCoords(wx0, wz0, wx1, wz0, wx0, wz1, DensityCoordType.POINT_POINT_POINT)
                            self.fieldsModifier:executeSet(spanVal)
                        end
                        spanStart = ix
                        spanVal = v
                    end
                end
                if spanVal > 0 then
                    local wx0 = -halfSize + spanStart * step + inset
                    local wx1 = -halfSize + (maxGx + 1) * step - inset
                    self.fieldsModifier:setParallelogramWorldCoords(wx0, wz0, wx1, wz0, wx0, wz1, DensityCoordType.POINT_POINT_POINT)
                    self.fieldsModifier:executeSet(spanVal)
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

    if job.gz > maxGz then
        self._fieldsPass1Job = nil
        self._fieldsScanGridDim = gridDim
        self._fieldsBakedVersion = job.scanVersion
        if useNative then
            self:finalizeFieldsVisOverlays()
        end
    end
end

function RH_MoistureMap:bakeFieldsFromScanner(scanner)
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

    -- Precompute union bounding box expanded by 1 coarse cell for outer margin fill
    local minGx, maxGx = gridDim - 1, 0
    local minGz, maxGz = gridDim - 1, 0
    local catByCompId = {}
    local presentCats = { false, false, false, false }
    for _, comp in ipairs(comps) do
        local cat = RH_MoistureMap.getFieldCategory(comp)
        catByCompId[comp.id] = cat
        presentCats[cat] = true
        if comp.minGx < minGx then minGx = comp.minGx end
        if comp.maxGx > maxGx then maxGx = comp.maxGx end
        if comp.minGz < minGz then minGz = comp.minGz end
        if comp.maxGz > maxGz then maxGz = comp.maxGz end
    end
    self._fieldsPresentCats = presentCats
    minGx = math.max(0, minGx - 1)
    maxGx = math.min(gridDim - 1, maxGx + 1)
    minGz = math.max(0, minGz - 1)
    maxGz = math.min(gridDim - 1, maxGz + 1)

    local rowBuf = self._fieldRow
    for ix = 1, gridDim do
        rowBuf[ix] = 0
    end

    local useNative = (self.useNativeOverlay and self.fieldsModifier ~= nil)
    local ring = 1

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
        ring = ring,
        scanVersion = scanner.clientScanVersion or 0
    }
end


function RH_MoistureMap:prewarmFieldsSync(triggerName)
    if g_dedicatedServer ~= nil or g_currentMission == nil or not g_currentMission:getIsClient() then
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

    local curSig = RH_FieldScanner.getActiveContractSignature(activeFarm)
    if self._fieldsPrewarmed == true
        and scanner.clientFarmId == activeFarm
        and scanner.clientSummary ~= nil
        and curSig == (scanner._lastClientContractSig or "") then
        if #(scanner.clientFarmComponents or {}) > 0 then
            return
        end
        local ownedFmls = RH_FieldScanner.getOwnedFarmlandSet(activeFarm)
        if next(ownedFmls) == nil and curSig == "" then
            return
        end
    end

    local t0 = nowSec()
    local ok = scanner:runClientFarmOverviewSync(activeFarm)
    if self._fieldsPass1Job ~= nil then
        self:stepFieldsPass1Bake(true)
    end

    self._fieldsPrewarmed = (ok == true)
    self._prewarmStage = 2
    self._prewarmDone = true

    local elapsed = math.max(0.0, nowSec() - t0)
    if Logging and Logging.info then
        local compCount = (scanner.clientFarmComponents ~= nil) and #scanner.clientFarmComponents or 0
        local cSig = (scanner._lastClientContractSig ~= nil and scanner._lastClientContractSig ~= "") and scanner._lastClientContractSig or "none"
        Logging.info(string.format(
            "RH [MoistureMap]: My Fields prewarm finished in %.2fs (trigger=%s, farm=%d, comps=%d, contracts=%s)",
            elapsed, tostring(triggerName), activeFarm, compCount, cSig
        ))
    end
end

