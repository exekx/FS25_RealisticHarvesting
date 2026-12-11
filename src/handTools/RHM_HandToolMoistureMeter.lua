-- ============================================================================
-- RHM_HandToolMoistureMeter.lua
-- Realistic Harvesting Mod - FS25 HandTool Specialization for Dual Probes
-- ============================================================================
-- Supports two physical handheld instruments configured via XML:
--   mode="grain" : RHM ProGrain M1   (standing crop, windrow, combine, trailer, bale)
--   mode="soil"  : RHM TerraProbe S1 (topsoil moisture, state, root digging drag, forecast)
-- ============================================================================

RHM_HandToolMoistureMeter = {}

local modName = g_currentModName
local SPEC_NAME = "spec_" .. modName .. ".rhmMoistureProbe"

local RAYCAST_MASK = (CollisionFlag.VEHICLE or 0)
    + (CollisionFlag.DYNAMIC_OBJECT or 0)
    + (CollisionFlag.TERRAIN or 0)
    + (CollisionFlag.STATIC_WORLD or 0)

local SOIL_TYPE_LABELS = {
    [1] = "rhm_probe_soiltype_loamy_sand",
    [2] = "rhm_probe_soiltype_sandy_loam",
    [3] = "rhm_probe_soiltype_loam",
    [4] = "rhm_probe_soiltype_silty_clay",
}

local MICRO_TAG_L10N = {
    hollow      = "rhm_probe_micro_hollow",
    ridge       = "rhm_probe_micro_ridge",
    north_slope = "rhm_probe_micro_north",
    south_slope = "rhm_probe_micro_south",
    field_edge  = "rhm_probe_micro_edge",
    open        = "rhm_probe_micro_open",
}

-- ----------------------------------------------------------------------------
-- HELPERS (ZERO-ALLOCATION TEXT & L10N UTILITIES)
-- ----------------------------------------------------------------------------

local function getL10n(key, fallback)
    if g_i18n ~= nil and g_i18n.hasText ~= nil and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback or key
end

local function resetTextState()
    if setTextVerticalAlignment ~= nil and RenderText ~= nil and RenderText.VERTICAL_ALIGN_BASELINE ~= nil then
        setTextVerticalAlignment(RenderText.VERTICAL_ALIGN_BASELINE)
    end
    if setTextAlignment ~= nil and RenderText ~= nil and RenderText.ALIGN_LEFT ~= nil then
        setTextAlignment(RenderText.ALIGN_LEFT)
    end
    if setTextBold ~= nil then setTextBold(false) end
    if setTextWrapWidth ~= nil then setTextWrapWidth(0) end
    if setTextLineHeightScale ~= nil and RenderText ~= nil and RenderText.DEFAULT_LINE_HEIGHT_SCALE ~= nil then
        setTextLineHeightScale(RenderText.DEFAULT_LINE_HEIGHT_SCALE)
    end
    if setTextLineBounds ~= nil then setTextLineBounds(0, 0) end
    if setTextFirstLineIndentation ~= nil then setTextFirstLineIndentation(0) end
    if setTextClipArea ~= nil then setTextClipArea(0, 0, 1, 1) end
    if setTextColor ~= nil then setTextColor(1, 1, 1, 1) end
end

local function formatHourClock(hourFloat)
    if hourFloat == nil then return "--:--" end
    local h = math.floor(hourFloat) % 24
    local m = math.floor((hourFloat - math.floor(hourFloat)) * 60 + 0.5)
    if m >= 60 then
        m = 0
        h = (h + 1) % 24
    end
    return string.format("%02d:%02d", h, m)
end

local function resolveCropFillInfo(fillTypeIdx)
    if fillTypeIdx == nil or fillTypeIdx == FillType.UNKNOWN or g_fillTypeManager == nil then
        return nil, nil
    end
    local ft = g_fillTypeManager:getFillTypeByIndex(fillTypeIdx)
    if ft == nil then
        return nil, nil
    end
    return ft.name, (ft.title or ft.name)
end

local function resolveMachineTypeForCrop(cropName)
    if RHM_MoistureSystem ~= nil and RHM_MoistureSystem.CROP_PROFILES ~= nil and cropName ~= nil then
        local prof = RHM_MoistureSystem.CROP_PROFILES[string.upper(cropName)]
        if prof ~= nil then
            if prof.mode == RHM_MoistureSystem.MODE_SOIL then
                return "root"
            elseif prof.mode == RHM_MoistureSystem.MODE_FORAGE then
                return "forage"
            elseif prof.mode == RHM_MoistureSystem.MODE_SURFACE then
                return "specialty"
            end
        end
    end
    return "grain"
end

-- ----------------------------------------------------------------------------
-- SPECIALIZATION REGISTRATION
-- ----------------------------------------------------------------------------

function RHM_HandToolMoistureMeter.prerequisitesPresent(specializations)
    return true
end

function RHM_HandToolMoistureMeter.registerXMLPaths(xmlSchema)
    xmlSchema:setXMLSpecializationType("RHM_HandToolMoistureMeter")
    xmlSchema:register(XMLValueType.STRING, "handTool.rhmMoistureProbe#mode", "Probe operating mode: grain or soil", "grain")
    xmlSchema:register(XMLValueType.FLOAT, "handTool.rhmMoistureProbe#scanDurationMs", "Measurement scan duration in ms", 1250)
    xmlSchema:register(XMLValueType.FLOAT, "handTool.rhmMoistureProbe#maxDistance", "Maximum target raycast distance in meters", 3.5)
    xmlSchema:setXMLSpecializationType()
end

function RHM_HandToolMoistureMeter.registerFunctions(handToolType)
    SpecializationUtil.registerFunction(handToolType, "startProbeScan", RHM_HandToolMoistureMeter.startProbeScan)
    SpecializationUtil.registerFunction(handToolType, "performProbeMeasurement", RHM_HandToolMoistureMeter.performProbeMeasurement)
    SpecializationUtil.registerFunction(handToolType, "sampleGrainTarget", RHM_HandToolMoistureMeter.sampleGrainTarget)
    SpecializationUtil.registerFunction(handToolType, "sampleSoilTarget", RHM_HandToolMoistureMeter.sampleSoilTarget)
    SpecializationUtil.registerFunction(handToolType, "playProbeSound", RHM_HandToolMoistureMeter.playProbeSound)
    SpecializationUtil.registerFunction(handToolType, "drawProbeHud", RHM_HandToolMoistureMeter.drawProbeHud)
end

function RHM_HandToolMoistureMeter.registerEventListeners(handToolType)
    SpecializationUtil.registerEventListener(handToolType, "onLoad", RHM_HandToolMoistureMeter)
    SpecializationUtil.registerEventListener(handToolType, "onDelete", RHM_HandToolMoistureMeter)
    SpecializationUtil.registerEventListener(handToolType, "onUpdate", RHM_HandToolMoistureMeter)
    SpecializationUtil.registerEventListener(handToolType, "onDraw", RHM_HandToolMoistureMeter)
    SpecializationUtil.registerEventListener(handToolType, "onHeldStart", RHM_HandToolMoistureMeter)
    SpecializationUtil.registerEventListener(handToolType, "onHeldEnd", RHM_HandToolMoistureMeter)
    SpecializationUtil.registerEventListener(handToolType, "onRegisterActionEvents", RHM_HandToolMoistureMeter)
end

-- ----------------------------------------------------------------------------
-- LIFECYCLE
-- ----------------------------------------------------------------------------

function RHM_HandToolMoistureMeter:onLoad(xmlFile)
    local spec = self[SPEC_NAME]
    if spec == nil then
        spec = {}
        self[SPEC_NAME] = spec
    end

    local mode = xmlFile:getValue("handTool.rhmMoistureProbe#mode", "grain")
    spec.mode = (mode == "soil") and "soil" or "grain"
    spec.scanDurationMs = math.max(300, xmlFile:getValue("handTool.rhmMoistureProbe#scanDurationMs", 1250))
    spec.maxDistance = math.max(1.5, xmlFile:getValue("handTool.rhmMoistureProbe#maxDistance", 3.5))

    spec.isHeldLocal = false
    spec.isScanning = false
    spec.scanElapsedMs = 0
    spec.hasReading = false
    spec.lastReadTimeMs = 0
    spec.activateActionEventId = nil

    -- Original graphics transform for subtle scan animation
    spec.origPosX, spec.origPosY, spec.origPosZ = 0, 0, 0
    spec.origRotX, spec.origRotY, spec.origRotZ = 0, 0, 0
    if self.graphicalNode ~= nil and entityExists(self.graphicalNode) then
        spec.origPosX, spec.origPosY, spec.origPosZ = getTranslation(self.graphicalNode)
        spec.origRotX, spec.origRotY, spec.origRotZ = getRotation(self.graphicalNode)
    end

    -- Pre-allocated buffers (zero allocations in onUpdate / onDraw)
    spec._sample = {}
    spec._rayHit = { hit = false, objectId = 0, x = 0, y = 0, z = 0, dist = 0 }
    spec._rayCallback = function(hitObjectId, x, y, z, distance)
        if hitObjectId ~= nil and hitObjectId ~= 0 then
            spec._rayHit.hit = true
            spec._rayHit.objectId = hitObjectId
            spec._rayHit.x = x
            spec._rayHit.y = y
            spec._rayHit.z = z
            spec._rayHit.dist = distance or 0
            return false
        end
        return true
    end

    spec.reading = {
        mode = spec.mode,
        valid = false,
        title = "",
        sourceTag = "",
        primaryPct = 0.0,
        limitPct = 14.5,
        primaryUnit = "% H2O",
        strawPct = 0.0,
        soilPct = 0.0,
        soilState = "optimal",
        soilTypeText = "",
        fieldId = 0,
        dragPct = 0.0,
        trendPerHour = 0.0,
        microText = "",
        forecastText = "",
        adviceText = "",
        severity = 0, -- 0=green, 1=yellow, 2=orange/red
        isRaining = false,
    }

    -- HUD background overlay (using single solid pixel slice or mod panel)
    if self.isClient then
        spec.bgOverlay = nil
        if g_overlayManager ~= nil and g_overlayManager.createOverlay ~= nil then
            spec.bgOverlay = g_overlayManager:createOverlay("rhmUi.panel_rounded", 0, 0, 1, 1)
        end
        if spec.bgOverlay == nil and g_baseUIFilename ~= nil then
            spec.bgOverlay = Overlay.new(g_baseUIFilename, 0, 0, 1, 1)
            spec.bgOverlay:setUVs(GuiUtils.getUVs({ 8, 8, 2, 2 }))
        end
        spec.barOverlay = nil
        if g_baseUIFilename ~= nil then
            spec.barOverlay = Overlay.new(g_baseUIFilename, 0, 0, 1, 1)
            spec.barOverlay:setUVs(GuiUtils.getUVs({ 8, 8, 2, 2 }))
        end
    end
end

function RHM_HandToolMoistureMeter:onDelete()
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    if spec.bgOverlay ~= nil then
        spec.bgOverlay:delete()
        spec.bgOverlay = nil
    end
    if spec.barOverlay ~= nil then
        spec.barOverlay:delete()
        spec.barOverlay = nil
    end
end

function RHM_HandToolMoistureMeter:onHeldStart()
    local player = self:getCarryingPlayer()
    if player == nil or not player.isOwner then
        return
    end
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    spec.isHeldLocal = true
    spec.isScanning = false
    spec.scanElapsedMs = 0
end

function RHM_HandToolMoistureMeter:onHeldEnd()
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    spec.isHeldLocal = false
    spec.isScanning = false
    spec.scanElapsedMs = 0

    if self.graphicalNode ~= nil and entityExists(self.graphicalNode) then
        setTranslation(self.graphicalNode, spec.origPosX, spec.origPosY, spec.origPosZ)
        setRotation(self.graphicalNode, spec.origRotX, spec.origRotY, spec.origRotZ)
    end
end

function RHM_HandToolMoistureMeter:onRegisterActionEvents()
    if not self:getIsActiveForInput(true) then
        return
    end
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    local _, eventId = self:addActionEvent(
        InputAction.ACTIVATE_HANDTOOL,
        self,
        RHM_HandToolMoistureMeter.onActivateAction,
        false, true, false, true, nil
    )
    spec.activateActionEventId = eventId
    if eventId ~= nil then
        local textKey = (spec.mode == "soil") and "rhm_probe_action_soil" or "rhm_probe_action_grain"
        local fallback = (spec.mode == "soil") and "Sample Soil Moisture" or "Measure Grain Moisture"
        g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_VERY_HIGH)
        g_inputBinding:setActionEventText(eventId, getL10n(textKey, fallback))
        g_inputBinding:setActionEventActive(eventId, true)
    end
end

function RHM_HandToolMoistureMeter:onActivateAction(actionName, inputValue)
    if inputValue == nil or inputValue <= 0 then
        return
    end
    self:startProbeScan()
end

-- ----------------------------------------------------------------------------
-- AUDIO & SCAN TRIGGER
-- ----------------------------------------------------------------------------

function RHM_HandToolMoistureMeter:playProbeSound(isComplete)
    if not self.isClient then return end
    if g_gui ~= nil and g_gui.soundPlayer ~= nil and GuiSoundPlayer ~= nil and GuiSoundPlayer.SOUND_SAMPLES ~= nil then
        local sampleKey = isComplete
            and (GuiSoundPlayer.SOUND_SAMPLES.SUCCESS or GuiSoundPlayer.SOUND_SAMPLES.NOTIFICATION or GuiSoundPlayer.SOUND_SAMPLES.CLICK)
            or GuiSoundPlayer.SOUND_SAMPLES.CLICK
        if sampleKey ~= nil then
            g_gui.soundPlayer:playSample(sampleKey)
        end
    end
end

function RHM_HandToolMoistureMeter:startProbeScan()
    local spec = self[SPEC_NAME]
    if spec == nil or spec.isScanning then
        return
    end
    spec.isScanning = true
    spec.scanElapsedMs = 0
    self:playProbeSound(false)
end

-- ----------------------------------------------------------------------------
-- UPDATE (ANIMATION + SCAN COMPLETION, ZERO ALLOCATIONS)
-- ----------------------------------------------------------------------------

function RHM_HandToolMoistureMeter:onUpdate(dt)
    local spec = self[SPEC_NAME]
    if spec == nil or not spec.isHeldLocal then
        return
    end

    if spec.isScanning then
        spec.scanElapsedMs = spec.scanElapsedMs + dt
        local progress = math.min(1.0, spec.scanElapsedMs / spec.scanDurationMs)

        -- Subtle instrument animation during sampling
        if self.graphicalNode ~= nil and entityExists(self.graphicalNode) then
            local wave = math.sin(progress * math.pi)
            if spec.mode == "soil" then
                -- Downward insertion plunge into topsoil and smooth withdrawal
                setTranslation(self.graphicalNode, spec.origPosX, spec.origPosY - 0.085 * wave, spec.origPosZ - 0.03 * wave)
                setRotation(self.graphicalNode, spec.origRotX + 0.14 * wave, spec.origRotY, spec.origRotZ)
            else
                -- Slight upward check + gentle grain cup shake
                local shake = math.sin(progress * math.pi * 6.0) * 0.008 * wave
                setTranslation(self.graphicalNode, spec.origPosX + shake, spec.origPosY + 0.025 * wave, spec.origPosZ)
                setRotation(self.graphicalNode, spec.origRotX - 0.10 * wave, spec.origRotY, spec.origRotZ + shake * 4.0)
            end
        end

        if spec.scanElapsedMs >= spec.scanDurationMs then
            spec.isScanning = false
            spec.scanElapsedMs = 0
            if self.graphicalNode ~= nil and entityExists(self.graphicalNode) then
                setTranslation(self.graphicalNode, spec.origPosX, spec.origPosY, spec.origPosZ)
                setRotation(self.graphicalNode, spec.origRotX, spec.origRotY, spec.origRotZ)
            end
            self:performProbeMeasurement()
            self:playProbeSound(true)
        end
    end
end

-- ----------------------------------------------------------------------------
-- TARGET RESOLUTION & 3-LAYER SAMPLING
-- ----------------------------------------------------------------------------

function RHM_HandToolMoistureMeter:resolveSamplePoint(player, spec)
    spec._rayHit.hit = false
    spec._rayHit.objectId = 0

    local px, py, pz = 0, 0, 0
    local dx, dy, dz = 0, 0, 1
    local hasRay = false

    if player ~= nil and player.getLookRay ~= nil then
        local rx, ry, rz, rdx, rdy, rdz = player:getLookRay()
        if rx ~= nil and rdx ~= nil then
            px, py, pz = rx, ry, rz
            dx, dy, dz = rdx, rdy, rdz
            hasRay = true
        end
    end

    if not hasRay and player ~= nil and player.rootNode ~= nil and entityExists(player.rootNode) then
        px, py, pz = getWorldTranslation(player.rootNode)
        py = py + 1.45
        dx, dy, dz = localDirectionToWorld(player.rootNode, 0, -0.25, 1)
        hasRay = true
    end

    if hasRay and raycastClosest ~= nil then
        raycastClosest(px, py, pz, dx, dy, dz, "raycastCallback", spec.maxDistance, spec, RAYCAST_MASK)
    end

    if spec._rayHit.hit then
        return spec._rayHit.x, spec._rayHit.y, spec._rayHit.z, spec._rayHit.objectId
    end

    -- Fallback: 1.35m ahead of player at terrain height
    local tx = px + dx * 1.35
    local tz = pz + dz * 1.35
    local ty = (g_currentMission ~= nil and g_currentMission.terrainRootNode ~= nil)
        and getTerrainHeightAtWorldPos(g_currentMission.terrainRootNode, tx, 0, tz)
        or py
    return tx, ty, tz, 0
end

-- Engine raycast callback entrypoint on spec table
local function attachRaycastMethod(spec)
    if spec.raycastCallback == nil then
        spec.raycastCallback = function(selfTable, hitObjectId, x, y, z, distance)
            if hitObjectId ~= nil and hitObjectId ~= 0 then
                selfTable._rayHit.hit = true
                selfTable._rayHit.objectId = hitObjectId
                selfTable._rayHit.x = x
                selfTable._rayHit.y = y
                selfTable._rayHit.z = z
                selfTable._rayHit.dist = distance or 0
                return false
            end
            return true
        end
    end
end

function RHM_HandToolMoistureMeter:performProbeMeasurement()
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    local player = self:getCarryingPlayer()
    if player == nil then return end

    attachRaycastMethod(spec)
    local tx, ty, tz, hitObjId = self:resolveSamplePoint(player, spec)

    local mSys = (g_realisticHarvestManager ~= nil and g_realisticHarvestManager.moistureSystem ~= nil)
        and g_realisticHarvestManager.moistureSystem
        or nil

    if spec.mode == "soil" then
        self:sampleSoilTarget(spec, mSys, tx, ty, tz)
    else
        self:sampleGrainTarget(spec, mSys, tx, ty, tz, hitObjId)
    end

    spec.hasReading = true
    spec.lastReadTimeMs = g_time or 0
end

local function formatForecastString(forecast)
    if forecast == nil then
        return getL10n("rhm_probe_forecast_na", "Forecast: N/A")
    end
    if forecast.status == "RAINING" then
        if forecast.dryAtHour ~= nil then
            return string.format("%s (~%s)", getL10n("rhm_probe_fc_raining", "Raining"), formatHourClock(forecast.dryAtHour))
        end
        return getL10n("rhm_probe_fc_raining", "Raining")
    elseif forecast.status == "RAIN_SOON" and forecast.nextRainInHours ~= nil then
        return string.format("%s (%.1fh)", getL10n("rhm_probe_fc_rain_soon", "Rain soon"), forecast.nextRainInHours)
    elseif forecast.status == "OPTIMAL" then
        return getL10n("rhm_probe_fc_ready", "Ready to harvest")
    elseif forecast.dryAtHour ~= nil and forecast.hoursUntilDry ~= nil then
        return string.format("%s ~%s (%.1fh)", getL10n("rhm_probe_fc_dry_at", "Safe at"), formatHourClock(forecast.dryAtHour), forecast.hoursUntilDry)
    elseif forecast.status == "WETTING" then
        return getL10n("rhm_probe_fc_wetting", "Moisture rising")
    end
    return getL10n("rhm_probe_fc_slow_dry", "Drying > 18h")
end

function RHM_HandToolMoistureMeter:sampleGrainTarget(spec, mSys, tx, ty, tz, hitObjId)
    local r = spec.reading
    r.mode = "grain"
    r.valid = false
    r.primaryUnit = "% H2O"
    r.fieldId = (g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil)
        and (g_farmlandManager:getFarmlandIdAtWorldPosition(tx, tz) or 0) or 0

    local cropName = nil
    local cropTitle = nil
    local sourceTag = "FIELD"
    local isPickup = false
    local overrideMoisture = nil

    -- 1) Check hit vehicle / trailer / combine / bale first
    if hitObjId ~= nil and hitObjId ~= 0 and g_currentMission ~= nil and g_currentMission.getNodeObject ~= nil then
        local obj = g_currentMission:getNodeObject(hitObjId)
        if obj ~= nil then
            if obj.spec_rhm_Combine ~= nil and obj.spec_rhm_Combine.data ~= nil then
                local cData = obj.spec_rhm_Combine.data
                if cData.cropName ~= nil and cData.cropName ~= "" and cData.cropName ~= "--" then
                    cropName = cData.cropName
                end
                if cData.moisture ~= nil and cData.moisture > 0 then
                    overrideMoisture = cData.moisture
                end
                sourceTag = "COMBINE"
            end

            if obj.spec_fillUnit ~= nil and obj.getFillUnits ~= nil then
                local fillUnits = obj:getFillUnits()
                if fillUnits ~= nil then
                    for i = 1, #fillUnits do
                        local fu = fillUnits[i]
                        if fu ~= nil and fu.fillLevel ~= nil and fu.fillLevel > 1.0 and fu.fillType ~= nil and fu.fillType ~= FillType.UNKNOWN then
                            local fn, ft = resolveCropFillInfo(fu.fillType)
                            if fn ~= nil and fn ~= "DIESEL" and fn ~= "DEF" and fn ~= "AIR" and fn ~= "ELECTRICCHARGE" then
                                cropName = fn
                                cropTitle = ft
                                if sourceTag ~= "COMBINE" then
                                    sourceTag = "TRAILER"
                                end
                                if overrideMoisture == nil and RHM_MoistureAdapter ~= nil and RHM_MoistureAdapter.getObjectMoisture ~= nil then
                                    local extObj = RHM_MoistureAdapter.getObjectMoisture(obj, fu.fillType)
                                    if extObj ~= nil and extObj > 0 then
                                        overrideMoisture = extObj
                                    end
                                end
                                break
                            end
                        end
                    end
                end
            elseif obj.getFillType ~= nil then
                local ftIdx = obj:getFillType()
                local fn, ft = resolveCropFillInfo(ftIdx)
                if fn ~= nil then
                    cropName = fn
                    cropTitle = ft
                    sourceTag = "BALE"
                end
            end
        end
    end

    -- 2) Standing crop at world position
    if cropName == nil and FSDensityMapUtil ~= nil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos ~= nil then
        local fruitIdx = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(tx, tz)
        if fruitIdx ~= nil and fruitIdx ~= FruitType.UNKNOWN and g_fruitTypeManager ~= nil then
            local fruitDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitIdx)
            if fruitDesc ~= nil and fruitDesc.fillType ~= nil then
                cropName = fruitDesc.fillType.name
                cropTitle = fruitDesc.fillType.title or fruitDesc.fillType.name
                sourceTag = "FIELD"
            end
        end
    end

    -- 3) Windrow / ground heap fallback
    if cropName == nil and DensityMapHeightUtil ~= nil and DensityMapHeightUtil.getFillTypeAtLine ~= nil then
        local ftIdx = DensityMapHeightUtil.getFillTypeAtLine(tx, ty + 0.6, tz, tx, ty - 0.6, tz, 0.35)
        if ftIdx ~= nil and ftIdx ~= FillType.UNKNOWN then
            local fn, ft = resolveCropFillInfo(ftIdx)
            if fn ~= nil then
                cropName = fn
                cropTitle = ft
                sourceTag = "WINDROW"
                isPickup = true
            end
        end
    end

    if cropName == nil then
        r.valid = false
        r.title = getL10n("rhm_probe_no_crop", "No crop detected")
        r.sourceTag = "--"
        r.primaryPct = 0.0
        r.limitPct = 14.5
        r.strawPct = 0.0
        r.trendPerHour = 0.0
        r.microText = "--"
        r.forecastText = getL10n("rhm_probe_aim_crop", "Aim at crop, swath, or trailer")
        r.adviceText = ""
        r.severity = 0
        return
    end

    if cropTitle == nil and g_fillTypeManager ~= nil then
        local ft = g_fillTypeManager:getFillTypeByName(cropName)
        cropTitle = (ft ~= nil and ft.title) or cropName
    end

    local machineType = resolveMachineTypeForCrop(cropName)
    local sample = nil
    local forecast = nil

    if mSys ~= nil then
        sample = mSys:sampleInto(spec._sample, tx, tz, cropName, machineType, isPickup)
        forecast = mSys:getHarvestWindowForecast(tx, tz, cropName, machineType, isPickup)
    end

    local primaryPct = overrideMoisture or (sample and sample.primaryMoisturePct) or 13.5
    local limitPct = (sample and sample.moistureLimitPct) or 14.5
    local strawPct = (sample and sample.strawWetnessPct) or 0.0
    local strawRatio = (sample and sample.strawWetnessRatio) or 0.0
    local isSoilCrop = (sample ~= nil and sample.moistureMode == RHM_MoistureSystem.MODE_SOIL)

    r.valid = true
    r.title = cropTitle or cropName
    r.sourceTag = sourceTag
    r.primaryPct = primaryPct
    r.limitPct = limitPct
    r.primaryUnit = isSoilCrop and "% SOIL" or "% H2O"
    r.strawPct = strawPct
    r.soilPct = (sample and sample.soilMoisturePct) or 18.0
    r.trendPerHour = (sample and sample.trendPerHour) or 0.0
    r.isRaining = (sample and sample.isRaining) == true

    local mTag = (sample and sample.microTag) or "open"
    r.microText = getL10n(MICRO_TAG_L10N[mTag] or "rhm_probe_micro_open", mTag)
    r.forecastText = formatForecastString(forecast)

    local excess = primaryPct - limitPct
    if isSoilCrop then
        r.adviceText = getL10n("rhm_probe_use_soil_probe", "Root crop: check with Soil Probe")
        r.severity = (excess > 4.0) and 2 or ((excess > 0.5) and 1 or 0)
    elseif excess > 3.5 then
        r.adviceText = getL10n("rhm_probe_adv_wait", "Too wet - wait for drying window")
        r.severity = 2
    elseif excess > 0.5 then
        r.adviceText = getL10n("rhm_probe_adv_tune", "Damp - tune Green Zone / slow down")
        r.severity = 1
    elseif strawRatio > 0.55 then
        r.adviceText = getL10n("rhm_probe_adv_dew", "Heavy dew on straw - avoid chopping")
        r.severity = 1
    else
        r.adviceText = getL10n("rhm_probe_adv_optimal", "Optimal harvest moisture")
        r.severity = 0
    end
end

function RHM_HandToolMoistureMeter:sampleSoilTarget(spec, mSys, tx, ty, tz)
    local r = spec.reading
    r.mode = "soil"
    r.valid = true
    r.primaryUnit = "% SOIL"
    r.fieldId = (g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil)
        and (g_farmlandManager:getFarmlandIdAtWorldPosition(tx, tz) or 0) or 0

    local sample = nil
    local forecast = nil
    if mSys ~= nil then
        sample = mSys:sampleInto(spec._sample, tx, tz, "SUGARBEET", "root", false)
        forecast = mSys:getHarvestWindowForecast(tx, tz, "SUGARBEET", "root", false)
    end

    local soilPct = (sample and sample.soilMoisturePct) or 19.0
    local limitPct = (sample and sample.moistureLimitPct) or 26.0
    local soilState = (sample and sample.soilState) or "optimal"
    local soilTypeIdx = (sample and sample.soilTypeIdx) or 3
    local excess = math.max(0.0, soilPct - limitPct)

    -- Matches RHM_LoadCalculator pSoil digging share drag formula (+0..35%)
    local dragPct = math.min(35.0, excess * 3.2)

    r.title = (r.fieldId > 0)
        and string.format("%s #%d", getL10n("rhm_probe_field_prefix", "Field"), r.fieldId)
        or getL10n("rhm_probe_topsoil", "Topsoil Sample")
    r.sourceTag = string.upper(soilState)
    r.primaryPct = soilPct
    r.limitPct = limitPct
    r.strawPct = (sample and sample.strawWetnessPct) or 0.0
    r.soilPct = soilPct
    r.soilState = soilState
    r.soilTypeText = getL10n(SOIL_TYPE_LABELS[soilTypeIdx] or "rhm_probe_soiltype_loam", "Loam")
    r.dragPct = dragPct
    r.trendPerHour = (sample and sample.trendPerHour) or 0.0
    r.isRaining = (sample and sample.isRaining) == true

    local mTag = (sample and sample.microTag) or "open"
    r.microText = getL10n(MICRO_TAG_L10N[mTag] or "rhm_probe_micro_open", mTag)
    r.forecastText = formatForecastString(forecast)

    if soilState == "muddy" or soilPct > 30.0 then
        r.adviceText = getL10n("rhm_probe_soil_muddy", "Muddy! High share drag & mud clog risk")
        r.severity = 2
    elseif soilState == "sticky" or soilPct > limitPct then
        r.adviceText = getL10n("rhm_probe_soil_sticky", "Sticky soil - open root cleaner turbines")
        r.severity = 1
    elseif soilState == "dry" then
        r.adviceText = getL10n("rhm_probe_soil_dry", "Dry firm ground - easy digging")
        r.severity = 0
    else
        r.adviceText = getL10n("rhm_probe_soil_optimal", "Optimal soil moisture for root harvest")
        r.severity = 0
    end
end

-- ----------------------------------------------------------------------------
-- DIGITAL LCD HUD CARD (ON-SCREEN TELEMETRY WHILE HELD)
-- ----------------------------------------------------------------------------

function RHM_HandToolMoistureMeter:onDraw()
    local spec = self[SPEC_NAME]
    if spec == nil or not spec.isHeldLocal then
        return
    end
    if g_gui ~= nil and g_gui:getIsGuiVisible() then
        return
    end
    self:drawProbeHud(spec)
end

function RHM_HandToolMoistureMeter:drawProbeHud(spec)
    local isSoil = (spec.mode == "soil")
    local cardW = 0.225
    local cardH = spec.hasReading and 0.225 or 0.095
    local cardX = 0.985 - cardW
    local cardY = 0.265

    -- Dark translucent chassis panel
    if spec.bgOverlay ~= nil then
        spec.bgOverlay:setPosition(cardX, cardY)
        spec.bgOverlay:setDimension(cardW, cardH)
        spec.bgOverlay:setColor(0.06, 0.08, 0.09, 0.88)
        spec.bgOverlay:render()
    end

    -- Top colored instrument accent bar (Amber for Grain, Green for Soil)
    if spec.barOverlay ~= nil then
        spec.barOverlay:setPosition(cardX + 0.004, cardY + cardH - 0.005)
        spec.barOverlay:setDimension(cardW - 0.008, 0.004)
        if isSoil then
            spec.barOverlay:setColor(0.32, 0.72, 0.34, 0.95)
        else
            spec.barOverlay:setColor(0.92, 0.66, 0.16, 0.95)
        end
        spec.barOverlay:render()
    end

    resetTextState()

    local padX = cardX + 0.011
    local rightX = cardX + cardW - 0.011
    local topY = cardY + cardH - 0.024

    -- Header title
    setTextBold(true)
    if isSoil then
        setTextColor(0.55, 0.92, 0.58, 1.0)
        renderText(padX, topY, 0.0135, getL10n("rhm_probe_hud_soil_title", "RHM TERRAPROBE S1 (SOIL)"))
    else
        setTextColor(0.98, 0.78, 0.28, 1.0)
        renderText(padX, topY, 0.0135, getL10n("rhm_probe_hud_grain_title", "RHM PROGRAIN M1 (GRAIN)"))
    end

    -- Scanning progress bar state
    if spec.isScanning then
        local pct = math.min(1.0, spec.scanElapsedMs / spec.scanDurationMs)
        setTextBold(false)
        setTextColor(0.85, 0.93, 0.95, 1.0)
        renderText(padX, topY - 0.026, 0.0125, getL10n("rhm_probe_scanning", "Sampling..."))

        if spec.barOverlay ~= nil then
            local barW = cardW - 0.022
            local barY = topY - 0.044
            spec.barOverlay:setPosition(padX, barY)
            spec.barOverlay:setDimension(barW, 0.010)
            spec.barOverlay:setColor(0.15, 0.20, 0.22, 0.95)
            spec.barOverlay:render()

            spec.barOverlay:setPosition(padX, barY)
            spec.barOverlay:setDimension(barW * pct, 0.010)
            if isSoil then
                spec.barOverlay:setColor(0.35, 0.82, 0.45, 0.95)
            else
                spec.barOverlay:setColor(0.95, 0.72, 0.20, 0.95)
            end
            spec.barOverlay:render()
        end

        resetTextState()
        return
    end

    if not spec.hasReading then
        setTextBold(false)
        setTextColor(0.78, 0.84, 0.86, 0.95)
        local hintKey = isSoil and "rhm_probe_hint_soil" or "rhm_probe_hint_grain"
        local hintFb = isSoil and "Press LMB to insert soil probe" or "Press LMB to sample crop or trailer"
        renderText(padX, topY - 0.032, 0.0125, getL10n(hintKey, hintFb))
        resetTextState()
        return
    end

    local r = spec.reading

    -- Source badge (top-right)
    setTextBold(true)
    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextColor(0.68, 0.78, 0.82, 0.95)
    renderText(rightX, topY, 0.0115, r.sourceTag)

    -- Crop / Field name
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(0.95, 0.97, 0.98, 1.0)
    renderText(padX, topY - 0.024, 0.014, r.title)

    if not r.valid then
        setTextBold(false)
        setTextColor(0.78, 0.82, 0.84, 0.95)
        renderText(padX, topY - 0.048, 0.012, r.forecastText)
        resetTextState()
        return
    end

    -- Big primary moisture readout
    local vr, vg, vb = 0.35, 0.90, 0.52
    if r.severity == 2 then
        vr, vg, vb = 0.96, 0.36, 0.28
    elseif r.severity == 1 then
        vr, vg, vb = 0.98, 0.78, 0.24
    end

    setTextBold(true)
    setTextColor(vr, vg, vb, 1.0)
    renderText(padX, topY - 0.056, 0.024, string.format("%.1f%s", r.primaryPct, r.primaryUnit))

    -- Safe limit + trend on right side
    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextBold(false)
    setTextColor(0.78, 0.85, 0.88, 0.95)
    renderText(rightX, topY - 0.044, 0.0115, string.format("%s %.1f%%", getL10n("rhm_probe_lbl_limit", "Safe <="), r.limitPct))

    local trSign = (r.trendPerHour >= 0) and "+" or ""
    if r.trendPerHour < -0.15 then
        setTextColor(0.45, 0.88, 0.58, 1.0)
    elseif r.trendPerHour > 0.15 then
        setTextColor(0.96, 0.52, 0.38, 1.0)
    else
        setTextColor(0.75, 0.80, 0.84, 0.95)
    end
    renderText(rightX, topY - 0.060, 0.0115, string.format("%s%.1f%%/h", trSign, r.trendPerHour))

    -- Secondary telemetry lines
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(false)
    local lineY = topY - 0.088
    local lineStep = 0.020

    if isSoil then
        setTextColor(0.84, 0.90, 0.92, 0.95)
        renderText(padX, lineY, 0.0115, string.format("%s: %s  |  %s: +%.0f%%",
            getL10n("rhm_probe_lbl_soiltype", "Soil"), r.soilTypeText,
            getL10n("rhm_probe_lbl_drag", "Share Drag"), r.dragPct))
    else
        setTextColor(0.84, 0.90, 0.92, 0.95)
        renderText(padX, lineY, 0.0115, string.format("%s: %.0f%%  |  %s: %.1f%%",
            getL10n("rhm_probe_lbl_dew", "Straw/Dew"), r.strawPct,
            getL10n("rhm_probe_lbl_soil", "Soil"), r.soilPct))
    end

    lineY = lineY - lineStep
    setTextColor(0.74, 0.82, 0.86, 0.95)
    renderText(padX, lineY, 0.0115, string.format("%s: %s",
        getL10n("rhm_probe_lbl_micro", "Microclimate"), r.microText))

    lineY = lineY - lineStep
    setTextColor(0.68, 0.88, 0.96, 0.98)
    renderText(padX, lineY, 0.0115, string.format("%s: %s",
        getL10n("rhm_probe_lbl_window", "Window"), r.forecastText))

    lineY = lineY - lineStep - 0.004
    setTextBold(true)
    setTextColor(vr, vg, vb, 1.0)
    renderText(padX, lineY, 0.0115, r.adviceText)

    resetTextState()
end
