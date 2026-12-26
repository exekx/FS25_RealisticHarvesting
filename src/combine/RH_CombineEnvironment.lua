-- EN: Field moisture telemetry sync and live weed-density sampling for rhm_Combine.
-- UA: Синхронізація телеметрії вологості та зчитування густоти бур'янів для rhm_Combine.

rhm_Combine = rhm_Combine or {}

local rhm_bitAND = RH_BitUtil.band
local rhm_bitShiftRight = RH_BitUtil.rshift

function rhm_Combine.clearMoistureTelemetry(spec)
    if spec == nil then
        return
    end
    local d = spec.data
    if d ~= nil then
        d.moisture = 0
        d.strawWetnessPct = 0
        d.strawWetnessRatio = 0
        d.moistureTrend = 0
    end
    local calc = spec.loadCalculator
    if calc ~= nil then
        calc.currentMoisture = 0
        calc.currentStrawWetnessRatio = 0
    end
end

---EN: Synchronizes crop moisture thresholds (limit, minDry, dryLossRate, mode) without sampling terrain.
---    Used on savegame load and while parked with grain in the bunker so UI/grading use real crop limits.
---UA: Синхронізує пороги вологості культури (limit, minDry, dryLossRate, mode) без семплювання рельєфу.
function rhm_Combine.syncCropMoistureThresholds(vehicle, spec)
    if vehicle == nil or spec == nil then
        return
    end
    local cropName = nil
    local fillTypeIdx = nil
    if rhm_Combine.hasBunkerCrop(vehicle) and vehicle.getFillUnitFillType and vehicle.spec_combine and vehicle.spec_combine.fillUnitIndex then
        local ft = vehicle:getFillUnitFillType(vehicle.spec_combine.fillUnitIndex)
        if ft ~= nil and ft ~= FillType.UNKNOWN then
            fillTypeIdx = ft
            if g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex then
                cropName = g_fillTypeManager:getFillTypeNameByIndex(ft)
            end
        end
    end
    if (cropName == nil or cropName == "") and spec.combineMemory and spec.combineMemory.currentCrop then
        cropName = spec.combineMemory.currentCrop
    end
    if (cropName == nil or cropName == "") and spec.lastFillType and spec.lastFillType ~= FillType.UNKNOWN then
        fillTypeIdx = spec.lastFillType
        if g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex then
            cropName = g_fillTypeManager:getFillTypeNameByIndex(spec.lastFillType)
        end
    end
    if cropName == nil or cropName == "" then
        return
    end

    local machineType = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local prof = (mSys and mSys.resolveCropProfile) and mSys:resolveCropProfile(cropName, machineType, false) or nil
    local lim = (prof and prof.limit) or 14.5
    local minDry = (prof and prof.minDry) or 0.0
    local dryRate = (prof and prof.dryLossRate) or 0.0
    local mode = (prof and prof.mode) or ((machineType == "root") and "soil" or "grain")

    if RHM_MoistureAdapter and RHM_MoistureAdapter.getMoistureSourceMode and RHM_MoistureAdapter.getMoistureSourceMode() == 2
        and mode ~= "soil" and mode ~= "forage" then
        if RHM_MoistureAdapter.getCropMoistureLimit then
            local extLim = RHM_MoistureAdapter.getCropMoistureLimit(cropName, fillTypeIdx, machineType, false)
            if extLim ~= nil and extLim > 0 then
                lim = extLim
                if minDry > 0 and minDry >= (extLim - 1.5) then
                    minDry = (extLim >= 6.5) and math.max(0.0, extLim - 2.5) or 0.0
                end
            end
        end
    end

    local d = spec.data
    if d ~= nil then
        d.moistureLimit = lim
        d.moistureMinDry = minDry
        d.dryLossRate = dryRate
        d.moistureMode = mode
    end
    local calc = spec.loadCalculator
    if calc ~= nil then
        calc.currentMoistureLimit = lim
        calc.currentMoistureMinDry = minDry
        calc.currentDryLossRate = dryRate
        calc.currentMoistureMode = mode
    end
    spec._lastThresholdCrop = cropName
end

---EN: Refreshes 3-layer moisture & microclimate telemetry into spec.data and spec.loadCalculator (zero allocations).
---    When preservePrimary is true (MP clients), keeps server-replicated primary moisture while updating local microclimate layers.
---UA: Оновлює 3-шарову телеметрію вологості та мікроклімату в spec.data і spec.loadCalculator (нуль алокацій).
function rhm_Combine.refreshMoistureTelemetry(vehicle, spec, fillTypeOverride, preferFieldPosition, preservePrimary)
    if vehicle == nil or spec == nil then
        return
    end
    local isMoistureEnabled = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false)

    if not isMoistureEnabled then
        if spec.data and not preservePrimary then
            spec.data.moisture = 0
            spec.data.strawWetnessPct = 0
            spec.data.strawWetnessRatio = 0
            spec.data.soilMoisturePct = 0
            spec.data.soilWetnessRatio = 0
            spec.data.moistureTrend = 0
        end
        if spec.loadCalculator then
            spec.loadCalculator.currentMoisture = 0
            spec.loadCalculator.currentStrawWetnessRatio = 0
            spec.loadCalculator.currentSoilMoisturePct = 0
            spec.loadCalculator.currentSoilWetnessRatio = 0
        end
        return
    end

    if not (RHM_MoistureAdapter and RHM_MoistureAdapter.sampleVehicleMoistureInto) then
        return
    end

    local fillType = fillTypeOverride or spec.lastFillType
    if not fillType or fillType == FillType.UNKNOWN then
        if vehicle.getFillUnitFillType and vehicle.spec_combine and vehicle.spec_combine.fillUnitIndex then
            fillType = vehicle:getFillUnitFillType(vehicle.spec_combine.fillUnitIndex)
        end
    end
    if not fillType or fillType == FillType.UNKNOWN then
        fillType = (spec.combineMemory and spec.combineMemory.currentCrop) or FillType.UNKNOWN
    end

    spec._moistureSample = spec._moistureSample or {}
    local sample = RHM_MoistureAdapter.sampleVehicleMoistureInto(spec._moistureSample, vehicle, fillType, preferFieldPosition)
    if sample == nil then
        return
    end

    local d = spec.data
    if d ~= nil then
        if not preservePrimary and sample.primaryMoisturePct and sample.primaryMoisturePct > 0 then
            d.moisture = sample.primaryMoisturePct
        end
        d.moistureLimit = sample.moistureLimitPct or d.moistureLimit or 14.5
        d.moistureMinDry = sample.moistureMinDryPct or 0.0
        d.dryLossRate = sample.dryLossRate or 0.0
        d.drynessIndex = sample.drynessIndex or 0.0
        d.soilFrost = sample.soilFrost or 0.0
        d.ambientTempC = sample.ambientTempC or 18.0
        d.soilTypeIdx = sample.soilTypeIdx or 0
        d.moistureMode = sample.moistureMode or "grain"
        if preservePrimary and (d.moisture or 0) <= 0.1 then
            d.strawWetnessPct = 0
            d.strawWetnessRatio = 0
        else
            d.strawWetnessPct = sample.strawWetnessPct or 0
            d.strawWetnessRatio = sample.strawWetnessRatio or 0
        end
        d.soilMoisturePct = sample.soilMoisturePct or 18.0
        d.soilWetnessRatio = sample.soilWetnessRatio or 0
        d.soilState = sample.soilState or "optimal"
        d.moistureTrend = (preservePrimary and (d.moisture or 0) <= 0.1) and 0 or (sample.trendPerHour or 0)
        d.microTag = sample.microTag or "flat"
        d.moistureSource = sample.source or "rhm"
    end

    local calc = spec.loadCalculator
    if calc ~= nil then
        if not preservePrimary and sample.primaryMoisturePct and sample.primaryMoisturePct > 0 then
            calc.currentMoisture = sample.primaryMoisturePct
        elseif preservePrimary then
            calc.currentMoisture = (d and d.moisture) or 0
        end
        calc.currentMoistureLimit = sample.moistureLimitPct or calc.currentMoistureLimit or 14.5
        calc.currentMoistureMinDry = sample.moistureMinDryPct or 0.0
        calc.currentDryLossRate = sample.dryLossRate or 0.0
        calc.currentDrynessIndex = sample.drynessIndex or 0.0
        calc.currentSoilFrost = sample.soilFrost or 0.0
        calc.currentSoilTypeIdx = sample.soilTypeIdx or 0
        calc.currentMoistureMode = sample.moistureMode or "grain"
        if preservePrimary and (calc.currentMoisture or 0) <= 0.1 then
            calc.currentStrawWetnessRatio = 0
        else
            calc.currentStrawWetnessRatio = sample.strawWetnessRatio or 0
        end
        calc.currentSoilMoisturePct = sample.soilMoisturePct or 18.0
        calc.currentSoilWetnessRatio = sample.soilWetnessRatio or 0
        calc.currentSoilState = sample.soilState or "optimal"
        calc.currentMoistureSource = sample.source or "rhm"
    end
end

---EN: Queries optional external crop-protection state when late herbicide leaves mature weeds
---    standing in the base-game density map. Returns a multiplier in [0.0, 0.04] while
---    herbicide protection is active on the farmland, or nil when untreated/unavailable.
---UA: Перевіряє опційний зовнішній стан захисту посівів, коли пізній гербіцид лишає
---    дорослі бур'яни видимими на карті щільності гри. Повертає множник [0.0, 0.04]
---    за активного гербіцидного захисту ділянки або nil, якщо поле не оброблене.
local function getExternalHerbicideWeedScale(mission, wx, wz)
    local sfm = mission and mission.soilFertilityManager
    if type(sfm) ~= "table" then
        return nil
    end

    local sfmSettings = sfm.settings
    if type(sfmSettings) == "table" and (sfmSettings.enabled == false or sfmSettings.weedPressure == false) then
        return nil
    end

    local soilSys = sfm.soilSystem
    if type(soilSys) ~= "table" or type(soilSys.fieldData) ~= "table" then
        return nil
    end

    local farmlandMgr = g_farmlandManager
    local farmlandId = (farmlandMgr and farmlandMgr.getFarmlandIdAtWorldPosition)
        and farmlandMgr:getFarmlandIdAtWorldPosition(wx, wz) or nil
    if not farmlandId or farmlandId <= 0 then
        return nil
    end

    local fieldEntry = soilSys.fieldData[farmlandId]
    if type(fieldEntry) ~= "table" then
        return nil
    end

    if (fieldEntry.herbicideDaysLeft or 0) > 0 then
        local pressureFrac = math.max(0.0, math.min(1.0, (fieldEntry.weedPressure or 0.0) / 100.0))
        return math.min(0.04, pressureFrac)
    end

    return nil
end

---EN: Samples live weed density at the cutterbar.
---    Strictly ignores sprayed/withered dead weeds and unweeded/clean ground.
---    Returns weed infestation ratio in range [0.00, 1.00].
---UA: Зчитує щільність живих бур'янів перед ріжучим брусом жатки.
---    Суворо ігнорує засохлі/оприскані бур'яни та чистий ґрунт без бур'янів.
---    Повертає коефіцієнт забур'яненості в діапазоні [0.00, 1.00].
function rhm_Combine.getLiveWeedRatio(vehicle)
    if g_realisticHarvestManager and g_realisticHarvestManager.settings and not g_realisticHarvestManager.settings:getEnableWeedLoad() then
        return 0.0
    end

    local mission = g_currentMission
    if not mission then
        return 0.0
    end
    local weedSystem = mission.weedSystem
    if not weedSystem or not weedSystem:getMapHasWeed() then
        return 0.0
    end
    if mission.missionInfo and mission.missionInfo.weedsEnabled == false then
        return 0.0
    end

    if rhm_Combine.weedLiveStates == nil then
        local liveStates = { [3] = true, [4] = true, [5] = true, [6] = true }
        local deadStates = {}
        local rep = weedSystem.getHerbicideReplacements and weedSystem:getHerbicideReplacements()
        local repTable = nil
        if type(rep) == "table" then
            if rep.weed and rep.weed.replacements then
                repTable = rep.weed.replacements
            elseif rep.replacements then
                repTable = rep.replacements
            else
                repTable = rep
            end
        end

        if repTable then
            liveStates = {}
            for sourceState, targetState in pairs(repTable) do
                if type(sourceState) == "number" and type(targetState) == "number" then
                    -- GIANTS Engine 10: targetState == 0 represents preventative spraying on invisible seedbed states (1 & 2).
                    -- Only targetState ~= 0 represents actual visible growing weeds (states 3, 4, 5, 6).
                    if targetState ~= 0 and sourceState ~= 0 then
                        liveStates[sourceState] = true
                    end
                    if targetState ~= 0 then
                        deadStates[targetState] = true
                    end
                end
            end
        end

        -- Fallback if repTable was empty or unconfigured
        if not next(liveStates) then
            liveStates = { [3] = true, [4] = true, [5] = true, [6] = true }
        end

        -- Strictly remove any withered/dead/sprayed states from liveStates
        for deadState, _ in pairs(deadStates) do
            liveStates[deadState] = nil
        end

        -- Strictly enforce state 0 (clean soil), state 1, and state 2 (invisible seedbed) are NEVER treated as live weeds
        liveStates[0] = nil
        liveStates[1] = nil
        liveStates[2] = nil

        local mapId, firstChannel, numChannels = weedSystem:getDensityMapData()
        rhm_Combine.weedMapId = mapId
        rhm_Combine.weedFirstChannel = firstChannel
        rhm_Combine.weedNumChannels = numChannels
        rhm_Combine.weedChannelMask = 2 ^ numChannels - 1
        rhm_Combine.weedLiveStates = liveStates
    end

    local mapId = rhm_Combine.weedMapId
    if not mapId or mapId == 0 then
        return 0.0
    end

    if RHM_DiagnosticTool and RHM_DiagnosticTool.isPerfEnabled == true then
        RHM_DiagnosticTool.perfCount("weedSample", 1)
    end

    -- 1. Identify primary cutter and cutting geometry
    local activeCutter = nil
    local cutters = rhm_Combine.getAllAttachedCutters(vehicle, vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine._attachedCuttersBuffer)
    for cutter, _ in pairs(cutters) do
        if cutter.getIsTurnedOn and cutter:getIsTurnedOn() then
            activeCutter = cutter
            break
        end
        if not activeCutter then
            activeCutter = cutter
        end
    end

    local isCutterOn = false
    local isCutterLowered = false
    if activeCutter then
        if activeCutter.getIsTurnedOn then
            isCutterOn = activeCutter:getIsTurnedOn()
        else
            isCutterOn = true
        end

        isCutterLowered = rhm_Combine.getIsCutterLowered(vehicle, activeCutter)
    end

    if not activeCutter or not isCutterOn or not isCutterLowered then
        return 0.0
    end

    local sx, sy, sz = nil, nil, nil
    local wx, wy, wz = nil, nil, nil
    local cutterWidth = 3.0
    local fx, _, fz = 0, 0, 1

    if activeCutter then
        local cutterNode = activeCutter.rootNode or (activeCutter.components and activeCutter.components[1] and activeCutter.components[1].node)
        if cutterNode then
            fx, _, fz = localDirectionToWorld(cutterNode, 0, 0, 1)
        end

        -- Primary Method: workArea defines exact left (start) and right (width) ends of the knife bar
        if activeCutter.spec_workArea and activeCutter.spec_workArea.workAreas then
            for _, wa in pairs(activeCutter.spec_workArea.workAreas) do
                if wa.start and wa.width then
                    sx, sy, sz = getWorldTranslation(wa.start)
                    wx, wy, wz = getWorldTranslation(wa.width)
                    cutterWidth = MathUtil.vector2Length(wx - sx, wz - sz)
                    if cutterWidth > 0.5 then
                        break
                    end
                end
            end
        end

        -- Fallback: estimate from cutterNode translation and working width
        if not sx and cutterNode then
            if activeCutter.getWorkingWidth then
                cutterWidth = activeCutter:getWorkingWidth() or 3.0
            elseif activeCutter.spec_cutter and activeCutter.spec_cutter.workingWidth then
                cutterWidth = activeCutter.spec_cutter.workingWidth
            end
            local rx, ry, rz = localDirectionToWorld(cutterNode, 1, 0, 0)
            local kx, ky, kz = localToWorld(cutterNode, 0, 0, 2.0)
            local halfW = cutterWidth * 0.5
            sx, sy, sz = kx - rx * halfW, ky - ry * halfW, kz - rz * halfW
            wx, wy, wz = kx + rx * halfW, ky + ry * halfW, kz + rz * halfW
        end
    end

    -- Fallback: self-propelled harvesters without separate header (grapes, olives, specialty)
    if not sx then
        local vehNode = vehicle.components and vehicle.components[1] and vehicle.components[1].node
        if vehNode then
            fx, _, fz = localDirectionToWorld(vehNode, 0, 0, 1)
            local rx, ry, rz = localDirectionToWorld(vehNode, 1, 0, 0)
            if vehicle.spec_workArea and vehicle.spec_workArea.workAreas then
                for _, wa in pairs(vehicle.spec_workArea.workAreas) do
                    if wa.start and wa.width then
                        sx, sy, sz = getWorldTranslation(wa.start)
                        wx, wy, wz = getWorldTranslation(wa.width)
                        cutterWidth = MathUtil.vector2Length(wx - sx, wz - sz)
                        if cutterWidth > 0.5 then
                            break
                        end
                    end
                end
            end
            if not sx then
                cutterWidth = (vehicle.getWorkingWidth and vehicle:getWorkingWidth()) or 3.0
                local kx, ky, kz = localToWorld(vehNode, 0, 0, 2.5)
                local halfW = cutterWidth * 0.5
                sx, sy, sz = kx - rx * halfW, ky - ry * halfW, kz - rz * halfW
                wx, wy, wz = kx + rx * halfW, ky + ry * halfW, kz + rz * halfW
            end
        end
    end

    if not sx or not wx then
        return 0.0
    end

    -- Look-ahead distance: 1.0m ahead of the cutterbar into uncut crop
    local lookAhead = 1.0
    local numSamples = math.max(3, math.min(9, math.ceil(cutterWidth / 1.8)))
    local firstChan = rhm_Combine.weedFirstChannel or 0
    local mask = rhm_Combine.weedChannelMask or 15
    local liveStates = rhm_Combine.weedLiveStates or { [3] = true, [4] = true, [5] = true, [6] = true }

    local liveCount = 0
    local validSamples = 0
    local sampleX, sampleZ = nil, nil
    local terrainRoot = mission.terrainRootNode

    for i = 0, numSamples - 1 do
        -- Sample strictly within the central 70% swath (0.15 to 0.85) to avoid ditch/roadside verge overhang
        local t = (numSamples == 1) and 0.5 or (0.15 + 0.70 * (i / (numSamples - 1)))
        local px = sx + (wx - sx) * t + fx * lookAhead
        local pz = sz + (wz - sz) * t + fz * lookAhead
        local py = (terrainRoot and getTerrainHeightAtWorldPos(terrainRoot, px, 0, pz)) or (sy + (wy - sy) * t)

        -- 1. Ensure sample coordinate is within an authentic cultivated field
        local inField = false
        if g_fieldManager and g_fieldManager.getFieldAtWorldPosition then
            local f = g_fieldManager:getFieldAtWorldPosition(px, pz)
            if f ~= nil then
                inField = true
            end
        end
        if not inField and FSDensityMapUtil and FSDensityMapUtil.getFieldDataAtWorldPosition then
            inField = FSDensityMapUtil.getFieldDataAtWorldPosition(px, py, pz) ~= nil
        end

        if inField then
            validSamples = validSamples + 1
            local d = getDensityAtWorldPos(mapId, px, py, pz)
            local s = rhm_bitAND(rhm_bitShiftRight(d, firstChan), mask)
            if liveStates[s] then
                liveCount = liveCount + 1
                sampleX = px
                sampleZ = pz
            end
        end
    end

    if validSamples == 0 or liveCount == 0 then
        return 0.0
    end

    local rawRatio = liveCount / validSamples
    local cx = (sx + wx) * 0.5 + fx * lookAhead
    local cz = (sz + wz) * 0.5 + fz * lookAhead
    local extScale = getExternalHerbicideWeedScale(mission, cx, cz)
    if extScale == nil and sampleX ~= nil then
        extScale = getExternalHerbicideWeedScale(mission, sampleX, sampleZ)
    end
    if extScale ~= nil then
        return rawRatio * extScale
    end

    return rawRatio
end
