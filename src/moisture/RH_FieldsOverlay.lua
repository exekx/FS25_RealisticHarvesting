-- EN: Scanned field boundaries/categories overlay baking & prewarming (LAYER_FIELDS),
--     extracted from RHM_MoistureMap.
-- UA: Запікання та попередній прогрів шару меж і категорій полів (LAYER_FIELDS).

RH_FieldsOverlay = {}

local BAKE_BUDGET_SEC = 0.0045
local BG_BAKE_BUDGET_SEC = 0.0014
local nowSec = function() return RHM_MoistureMap._nowSec() end
local resolveActiveFarmId = function() return RHM_MoistureMap._resolveActiveFarmId() end
local isFieldGroundAt = RHM_MoistureMap.isFieldGroundAt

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

