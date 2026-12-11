-- ============================================================================
-- RHM_HandToolMoistureMeter.lua
-- Realistic Harvesting Mod - FS25 HandTool Specialization for Dual Probes
-- ============================================================================
-- Supports two physical handheld instruments configured via XML:
--   mode="grain" : RHM ProGrain M1   (standing crop, windrow, combine, trailer, bale)
--   mode="soil"  : RHM TerraProbe S1 (topsoil moisture, state, root digging drag, forecast)
-- Styled natively with FS25 HUD.COLOR.BACKGROUND, rhm_atlas.dds 9-slice, and RHM_UIColors.
-- ============================================================================

RHM_HandToolMoistureMeter = {}

local modName = g_currentModName
local modDirectory = g_currentModDirectory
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

-- 9-slice coordinates in textures/rhm_atlas.dds (1024x1024), identical to RHMDraggableHUD
local PANEL_9SLICE_PX = {
    topLeft     = {  0, 384,  5,  5 },
    top         = {  5, 384, 54,  5 },
    topRight    = { 59, 384,  5,  5 },
    left        = {  0, 389,  5, 54 },
    center      = {  5, 389, 54, 54 },
    right       = { 59, 389,  5, 54 },
    bottomLeft  = {  0, 443,  5,  5 },
    bottom      = {  5, 443, 54,  5 },
    bottomRight = { 59, 443,  5,  5 },
}

-- ----------------------------------------------------------------------------
-- HELPERS (ZERO-ALLOCATION RENDERING & L10N UTILITIES)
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

local function renderSlice(overlay, sx, sy, sw, sh, uvs)
    if sw <= 0 or sh <= 0 or uvs == nil then return end
    overlay:setPosition(sx, sy)
    overlay:setDimension(sw, sh)
    overlay:setUVs(uvs)
    overlay:render()
end

local function drawRoundedPanel(spec, x, y, w, h, r, g, b, a)
    local ov = spec.roundedOverlay
    local uvs = spec.roundedUVs
    if ov == nil or uvs == nil then return end

    local cornerH = 5 * (g_pixelSizeY or (1 / 1080))
    local cornerW = 5 * (g_pixelSizeX or (1 / 1920))
    local midW = math.max(0, w - 2 * cornerW)
    local midH = math.max(0, h - 2 * cornerH)

    ov:setColor(r, g, b, a)
    -- Bottom row
    renderSlice(ov, x,               y, cornerW, cornerH, uvs.bottomLeft)
    renderSlice(ov, x + cornerW,     y, midW,    cornerH, uvs.bottom)
    renderSlice(ov, x + w - cornerW, y, cornerW, cornerH, uvs.bottomRight)
    -- Middle row
    renderSlice(ov, x,               y + cornerH, cornerW, midH, uvs.left)
    renderSlice(ov, x + cornerW,     y + cornerH, midW,    midH, uvs.center)
    renderSlice(ov, x + w - cornerW, y + cornerH, cornerW, midH, uvs.right)
    -- Top row
    renderSlice(ov, x,               y + h - cornerH, cornerW, cornerH, uvs.topLeft)
    renderSlice(ov, x + cornerW,     y + h - cornerH, midW,    cornerH, uvs.top)
    renderSlice(ov, x + w - cornerW, y + h - cornerH, cornerW, cornerH, uvs.topRight)
end

local function drawRect(spec, x, y, w, h, r, g, b, a)
    local ov = spec.rectOverlay
    if ov == nil or w <= 0 or h <= 0 then return end
    ov:setPosition(x, y)
    ov:setDimension(w, h)
    ov:setColor(r, g, b, a)
    ov:render()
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

local function formatForecastString(forecast)
    if forecast == nil then
        return getL10n("rhm_probe_forecast_na", "N/A")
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

local function getSeverityColor(severity)
    local green  = (RHM_UIColors and RHM_UIColors.GREEN)  or { 0.61, 0.85, 0.15, 1.0 }
    local yellow = (RHM_UIColors and RHM_UIColors.YELLOW) or { 0.95, 0.85, 0.12, 1.0 }
    local orange = (RHM_UIColors and RHM_UIColors.ORANGE) or { 0.98, 0.52, 0.10, 1.0 }
    local red    = (RHM_UIColors and RHM_UIColors.RED)    or { 0.96, 0.22, 0.20, 1.0 }
    if severity == 3 then
        return red[1], red[2], red[3]
    elseif severity == 2 then
        return orange[1], orange[2], orange[3]
    elseif severity == 1 then
        return yellow[1], yellow[2], yellow[3]
    end
    return green[1], green[2], green[3]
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
    xmlSchema:register(XMLValueType.FLOAT, "handTool.rhmMoistureProbe#scanDurationMs", "Measurement scan duration in ms", 1200)
    xmlSchema:register(XMLValueType.FLOAT, "handTool.rhmMoistureProbe#maxDistance", "Maximum target raycast distance in meters", 3.5)
    xmlSchema:setXMLSpecializationType()
end

function RHM_HandToolMoistureMeter.registerFunctions(handToolType)
    SpecializationUtil.registerFunction(handToolType, "startProbeScan", RHM_HandToolMoistureMeter.startProbeScan)
    SpecializationUtil.registerFunction(handToolType, "resolveSamplePoint", RHM_HandToolMoistureMeter.resolveSamplePoint)
    SpecializationUtil.registerFunction(handToolType, "updateAimPreview", RHM_HandToolMoistureMeter.updateAimPreview)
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
    spec.scanDurationMs = math.max(300, xmlFile:getValue("handTool.rhmMoistureProbe#scanDurationMs", 1200))
    spec.maxDistance = math.max(1.5, xmlFile:getValue("handTool.rhmMoistureProbe#maxDistance", 3.5))

    spec.isHeldLocal = false
    spec.isScanning = false
    spec.scanElapsedMs = 0
    spec.hasReading = false
    spec.lastReadTimeMs = 0
    spec.aimTimerMs = 0
    spec.aimTargetText = ""
    spec.activateActionEventId = nil

    spec.origPosX, spec.origPosY, spec.origPosZ = 0, 0, 0
    spec.origRotX, spec.origRotY, spec.origRotZ = 0, 0, 0
    if self.graphicalNode ~= nil and entityExists(self.graphicalNode) then
        spec.origPosX, spec.origPosY, spec.origPosZ = getTranslation(self.graphicalNode)
        spec.origRotX, spec.origRotY, spec.origRotZ = getRotation(self.graphicalNode)
    end

    -- Pre-allocated buffers (zero allocations in onUpdate / onDraw)
    spec._sample = {}
    spec._rayHit = { hit = false, objectId = 0, x = 0, y = 0, z = 0, dist = 0 }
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

    spec.reading = {
        mode = spec.mode,
        valid = false,
        title = "",
        sourceTag = "",
        statusBadge = "",
        primaryPct = 0.0,
        limitPct = 14.5,
        primaryLabel = "GRAIN MOISTURE",
        strawPct = 0.0,
        strawText = "",
        soilPct = 0.0,
        soilState = "optimal",
        soilStateText = "",
        soilTypeText = "",
        fieldId = 0,
        dragPct = 0.0,
        trendPerHour = 0.0,
        microText = "",
        forecastText = "",
        adviceText = "",
        severity = 0, -- 0=green, 1=yellow, 2=orange, 3=red
        isRaining = false,
    }

    -- Load RHM native 9-slice atlas & icon overlays (identical to RHMDraggableHUD)
    if self.isClient then
        local atlasPath = (self.baseDirectory or modDirectory) .. "textures/rhm_atlas.dds"
        spec.roundedOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
        spec.roundedUVs = {}
        for k, coords in pairs(PANEL_9SLICE_PX) do
            spec.roundedUVs[k] = GuiUtils.getUVs(coords, { 1024, 1024 })
        end

        spec.rectOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
        spec.rectOverlay:setUVs(GuiUtils.getUVs({ 516, 260, 56, 56 }, { 1024, 1024 }))

        local iconRect = (spec.mode == "soil") and { 64, 320, 64, 64 } or { 192, 256, 64, 64 }
        spec.headerIconOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
        spec.headerIconOverlay:setUVs(GuiUtils.getUVs(iconRect, { 1024, 1024 }))
    end
end

function RHM_HandToolMoistureMeter:onDelete()
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    if spec.roundedOverlay ~= nil then
        spec.roundedOverlay:delete()
        spec.roundedOverlay = nil
    end
    if spec.rectOverlay ~= nil then
        spec.rectOverlay:delete()
        spec.rectOverlay = nil
    end
    if spec.headerIconOverlay ~= nil then
        spec.headerIconOverlay:delete()
        spec.headerIconOverlay = nil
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
    spec.aimTimerMs = 250 -- refresh live aim target immediately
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
-- UPDATE (LIVE AIM PREVIEW + SCAN ANIMATION, ZERO ALLOCATIONS)
-- ----------------------------------------------------------------------------

function RHM_HandToolMoistureMeter:onUpdate(dt)
    local spec = self[SPEC_NAME]
    if spec == nil or not spec.isHeldLocal then
        return
    end

    -- Throttled live aim target indicator (every 250ms) so user sees what LMB will sample
    spec.aimTimerMs = spec.aimTimerMs + dt
    if spec.aimTimerMs >= 250 then
        spec.aimTimerMs = 0
        self:updateAimPreview(spec)
    end

    if spec.isScanning then
        spec.scanElapsedMs = spec.scanElapsedMs + dt
        local progress = math.min(1.0, spec.scanElapsedMs / spec.scanDurationMs)

        if self.graphicalNode ~= nil and entityExists(self.graphicalNode) then
            local wave = math.sin(progress * math.pi)
            if spec.mode == "soil" then
                setTranslation(self.graphicalNode, spec.origPosX, spec.origPosY - 0.085 * wave, spec.origPosZ - 0.025 * wave)
                setRotation(self.graphicalNode, spec.origRotX + 0.12 * wave, spec.origRotY, spec.origRotZ)
            else
                local shake = math.sin(progress * math.pi * 6.0) * 0.007 * wave
                setTranslation(self.graphicalNode, spec.origPosX + shake, spec.origPosY + 0.022 * wave, spec.origPosZ)
                setRotation(self.graphicalNode, spec.origRotX - 0.08 * wave, spec.origRotY, spec.origRotZ + shake * 3.5)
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

    local tx = px + dx * 1.35
    local tz = pz + dz * 1.35
    local ty = (g_currentMission ~= nil and g_currentMission.terrainRootNode ~= nil)
        and getTerrainHeightAtWorldPos(g_currentMission.terrainRootNode, tx, 0, tz)
        or py
    return tx, ty, tz, 0
end

function RHM_HandToolMoistureMeter:updateAimPreview(spec)
    local player = self:getCarryingPlayer()
    if player == nil then
        spec.aimTargetText = "--"
        return
    end

    local tx, ty, tz, hitObjId = self:resolveSamplePoint(player, spec)
    local flId = (g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil)
        and (g_farmlandManager:getFarmlandIdAtWorldPosition(tx, tz) or 0) or 0

    if spec.mode == "soil" then
        if flId > 0 then
            spec.aimTargetText = string.format("%s #%d (%s)",
                getL10n("rhm_probe_field_prefix", "Field"), flId, getL10n("rhm_probe_topsoil", "Topsoil"))
        else
            spec.aimTargetText = getL10n("rhm_probe_topsoil", "Topsoil")
        end
        return
    end

    -- Grain mode target preview: vehicle / bale -> standing crop -> windrow
    if hitObjId ~= nil and hitObjId ~= 0 and g_currentMission ~= nil and g_currentMission.getNodeObject ~= nil then
        local obj = g_currentMission:getNodeObject(hitObjId)
        if obj ~= nil then
            if obj.spec_rhm_Combine ~= nil and obj.getFullName ~= nil then
                spec.aimTargetText = obj:getFullName()
                return
            elseif obj.spec_fillUnit ~= nil and obj.getFullName ~= nil then
                spec.aimTargetText = obj:getFullName()
                return
            elseif obj.getFillType ~= nil then
                local _, ft = resolveCropFillInfo(obj:getFillType())
                if ft ~= nil then
                    spec.aimTargetText = string.format("%s (%s)", ft, "Bale")
                    return
                end
            end
        end
    end

    if FSDensityMapUtil ~= nil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos ~= nil then
        local fruitIdx = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(tx, tz)
        if fruitIdx ~= nil and fruitIdx ~= FruitType.UNKNOWN and g_fruitTypeManager ~= nil then
            local fruitDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitIdx)
            if fruitDesc ~= nil and fruitDesc.fillType ~= nil then
                local cname = fruitDesc.fillType.title or fruitDesc.fillType.name
                if flId > 0 then
                    spec.aimTargetText = string.format("%s (%s #%d)", cname, getL10n("rhm_probe_field_prefix", "Field"), flId)
                else
                    spec.aimTargetText = cname
                end
                return
            end
        end
    end

    if DensityMapHeightUtil ~= nil and DensityMapHeightUtil.getFillTypeAtLine ~= nil then
        local ftIdx = DensityMapHeightUtil.getFillTypeAtLine(tx, ty + 0.6, tz, tx, ty - 0.6, tz, 0.35)
        if ftIdx ~= nil and ftIdx ~= FillType.UNKNOWN then
            local _, ft = resolveCropFillInfo(ftIdx)
            if ft ~= nil then
                spec.aimTargetText = string.format("%s (Windrow)", ft)
                return
            end
        end
    end

    spec.aimTargetText = getL10n("rhm_probe_no_crop", "No crop in range")
end

function RHM_HandToolMoistureMeter:performProbeMeasurement()
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    local player = self:getCarryingPlayer()
    if player == nil then return end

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

function RHM_HandToolMoistureMeter:sampleGrainTarget(spec, mSys, tx, ty, tz, hitObjId)
    local r = spec.reading
    r.mode = "grain"
    r.valid = false
    r.fieldId = (g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil)
        and (g_farmlandManager:getFarmlandIdAtWorldPosition(tx, tz) or 0) or 0

    local cropName = nil
    local cropTitle = nil
    local sourceTag = "FIELD"
    local isPickup = false
    local overrideMoisture = nil

    -- 1) Vehicle / Combine / Trailer / Bale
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

    -- 2) Standing crop at world pos
    if cropName == nil and FSDensityMapUtil ~= nil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos ~= nil then
        local fruitIdx = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(tx, tz)
        if fruitIdx ~= nil and fruitIdx ~= FruitType.UNKNOWN and g_fruitTypeManager ~= nil then
            local fruitDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitIdx)
            if fruitDesc ~= nil and fruitDesc.fillType ~= nil then
                cropName = fruitDesc.fillType.name
                cropTitle = fruitDesc.fillType.title or fruitDesc.fillType.name
                sourceTag = (r.fieldId > 0) and string.format("FIELD #%d", r.fieldId) or "FIELD"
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
        r.statusBadge = "--"
        r.primaryPct = 0.0
        r.limitPct = 14.5
        r.strawPct = 0.0
        r.trendPerHour = 0.0
        r.microText = "--"
        r.forecastText = getL10n("rhm_probe_aim_crop", "Aim at standing crop, swath, or trailer")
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
    r.primaryLabel = isSoilCrop and getL10n("rhm_probe_unit_soil", "SOIL MOISTURE") or getL10n("rhm_probe_unit_grain", "GRAIN MOISTURE")
    r.strawPct = strawPct
    if strawRatio > 0.60 then
        r.strawText = string.format("%.0f%% (%s)", strawPct, getL10n("rhm_probe_dew_heavy", "Heavy Dew"))
    elseif strawRatio > 0.30 then
        r.strawText = string.format("%.0f%% (%s)", strawPct, getL10n("rhm_probe_dew_damp", "Damp"))
    else
        r.strawText = string.format("%.0f%% (%s)", strawPct, getL10n("rhm_probe_dew_dry", "Dry"))
    end
    r.soilPct = (sample and sample.soilMoisturePct) or 18.0
    r.trendPerHour = (sample and sample.trendPerHour) or 0.0
    r.isRaining = (sample and sample.isRaining) == true

    local mTag = (sample and sample.microTag) or "open"
    r.microText = getL10n(MICRO_TAG_L10N[mTag] or "rhm_probe_micro_open", mTag)
    r.forecastText = formatForecastString(forecast)

    local excess = primaryPct - limitPct
    if isSoilCrop then
        r.adviceText = getL10n("rhm_probe_use_soil_probe", "Root crop: check with Soil Probe")
        r.statusBadge = (excess > 4.0) and "MUDDY" or ((excess > 0.5) and "STICKY" or "OPTIMAL")
        r.severity = (excess > 4.0) and 3 or ((excess > 0.5) and 1 or 0)
    elseif excess > 3.5 then
        r.adviceText = getL10n("rhm_probe_adv_wait", "Too wet - wait for drying window")
        r.statusBadge = "TOO WET"
        r.severity = 3
    elseif excess > 0.5 then
        r.adviceText = getL10n("rhm_probe_adv_tune", "Damp - tune Green Zone / slow down")
        r.statusBadge = "DAMP"
        r.severity = 2
    elseif strawRatio > 0.55 then
        r.adviceText = getL10n("rhm_probe_adv_dew", "Heavy dew on straw - avoid chopping")
        r.statusBadge = "HEAVY DEW"
        r.severity = 1
    else
        r.adviceText = getL10n("rhm_probe_adv_optimal", "Optimal harvest moisture")
        r.statusBadge = "OPTIMAL"
        r.severity = 0
    end
end

function RHM_HandToolMoistureMeter:sampleSoilTarget(spec, mSys, tx, ty, tz)
    local r = spec.reading
    r.mode = "soil"
    r.valid = true
    r.primaryLabel = getL10n("rhm_probe_unit_soil", "SOIL MOISTURE")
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
    local dragPct = math.min(35.0, excess * 3.2)

    r.soilTypeText = getL10n(SOIL_TYPE_LABELS[soilTypeIdx] or "rhm_probe_soiltype_loam", "Loam")
    r.title = (r.fieldId > 0)
        and string.format("%s #%d (%s)", getL10n("rhm_probe_field_prefix", "Field"), r.fieldId, r.soilTypeText)
        or string.format("%s (%s)", getL10n("rhm_probe_topsoil", "Topsoil"), r.soilTypeText)
    r.sourceTag = (r.fieldId > 0) and string.format("FIELD #%d", r.fieldId) or "TOPSOIL"
    r.primaryPct = soilPct
    r.limitPct = limitPct
    r.strawPct = (sample and sample.strawWetnessPct) or 0.0
    r.soilPct = soilPct
    r.soilState = soilState
    r.soilStateText = string.upper(soilState)
    r.dragPct = dragPct
    r.trendPerHour = (sample and sample.trendPerHour) or 0.0
    r.isRaining = (sample and sample.isRaining) == true

    local mTag = (sample and sample.microTag) or "open"
    r.microText = getL10n(MICRO_TAG_L10N[mTag] or "rhm_probe_micro_open", mTag)
    r.forecastText = formatForecastString(forecast)

    if soilState == "muddy" or soilPct > 30.0 then
        r.adviceText = getL10n("rhm_probe_soil_muddy", "Muddy! High share drag & mud clog risk")
        r.statusBadge = "MUDDY"
        r.severity = 3
    elseif soilState == "sticky" or soilPct > limitPct then
        r.adviceText = getL10n("rhm_probe_soil_sticky", "Sticky soil - open root cleaner turbines")
        r.statusBadge = "STICKY"
        r.severity = 2
    elseif soilState == "dry" then
        r.adviceText = getL10n("rhm_probe_soil_dry", "Dry firm ground - easy digging")
        r.statusBadge = "DRY"
        r.severity = 0
    else
        r.adviceText = getL10n("rhm_probe_soil_optimal", "Optimal soil moisture for root harvest")
        r.statusBadge = "OPTIMAL"
        r.severity = 0
    end
end

-- ----------------------------------------------------------------------------
-- AUTHENTIC FS25 / RHM HUD TELEMETRY CARD (STACKED ABOVE FIELD INFO)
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

local function drawKeyValueRow(padX, rightX, y, fs, label, value, vr, vg, vb)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(false)
    setTextColor(0.68, 0.72, 0.76, 0.95)
    renderText(padX, y, fs, label)

    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextBold(true)
    setTextColor(vr or 0.95, vg or 0.96, vb or 0.97, 1.0)
    renderText(rightX, y, fs, value)
end

function RHM_HandToolMoistureMeter:drawProbeHud(spec)
    local uiScale = (g_gameSettings ~= nil and g_gameSettings:getValue("uiScale")) or 1.0
    local isSoil = (spec.mode == "soil")
    local hasData = spec.hasReading and not spec.isScanning

    local cardW = 0.215 * uiScale
    local cardH = (hasData and (spec.reading.valid and 0.242 or 0.132) or 0.108) * uiScale
    local cardX = 0.988 - cardW
    local cardY = 0.220 * uiScale

    -- Native FS25 HUD background color (identical to Field Info & RHMDraggableHUD)
    local bg = (HUD ~= nil and HUD.COLOR ~= nil and HUD.COLOR.BACKGROUND) or { 0.015, 0.015, 0.015, 0.85 }
    drawRoundedPanel(spec, cardX, cardY, cardW, cardH, bg[1], bg[2], bg[3], bg[4])

    -- Subtle inner top highlight line (FS25 green for Soil, RHM amber/cyan accent for Grain)
    local accentR, accentG, accentB = 0.95, 0.72, 0.14
    if isSoil then
        local gCol = (RHM_UIColors and RHM_UIColors.GREEN) or { 0.61, 0.85, 0.15, 1.0 }
        accentR, accentG, accentB = gCol[1], gCol[2], gCol[3]
    end
    local pxH = g_pixelSizeY or (1 / 1080)
    drawRect(spec, cardX + 0.005 * uiScale, cardY + cardH - 3 * pxH, cardW - 0.010 * uiScale, 2.5 * pxH, accentR, accentG, accentB, 0.95)

    resetTextState()

    local padX = cardX + 0.011 * uiScale
    local rightX = cardX + cardW - 0.011 * uiScale
    local topY = cardY + cardH - 0.025 * uiScale

    -- Header icon (from rhm_atlas.dds) + Title
    local iconH = 0.018 * uiScale
    local iconW = iconH / (g_screenAspectRatio or (16 / 9))
    if spec.headerIconOverlay ~= nil then
        spec.headerIconOverlay:setPosition(padX, topY - 0.003 * uiScale)
        spec.headerIconOverlay:setDimension(iconW, iconH)
        spec.headerIconOverlay:setColor(accentR, accentG, accentB, 1.0)
        spec.headerIconOverlay:render()
    end

    setTextBold(true)
    setTextColor(1.0, 1.0, 1.0, 1.0)
    local titleStr = isSoil
        and getL10n("rhm_probe_hud_soil_title", "RHM TERRAPROBE S1")
        or getL10n("rhm_probe_hud_grain_title", "RHM PROGRAIN M1")
    renderText(padX + iconW + 0.005 * uiScale, topY, 0.0125 * uiScale, titleStr)

    -- Top-right source/mode badge
    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextBold(true)
    setTextColor(accentR, accentG, accentB, 0.95)
    local badgeTop = (hasData and spec.reading.sourceTag ~= "" and spec.reading.sourceTag)
        or (isSoil and "SOIL" or "GRAIN")
    renderText(rightX, topY, 0.0105 * uiScale, badgeTop)

    -- Header 1px divider
    local divY = topY - 0.009 * uiScale
    drawRect(spec, padX, divY, cardW - 0.022 * uiScale, pxH, 1.0, 1.0, 1.0, 0.14)

    local fsSmall = 0.0110 * uiScale
    local fsTiny  = 0.0100 * uiScale

    -- STATE 1: ACTIVE SCANNING PROGRESS BAR
    if spec.isScanning then
        local pct = math.min(1.0, spec.scanElapsedMs / spec.scanDurationMs)
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextBold(false)
        setTextColor(0.88, 0.92, 0.95, 1.0)
        renderText(padX, divY - 0.022 * uiScale, fsSmall, string.format("%s  (%s)",
            getL10n("rhm_probe_scanning", "Sampling..."), spec.aimTargetText))

        local barW = cardW - 0.022 * uiScale
        local barY = divY - 0.042 * uiScale
        local barH = 0.008 * uiScale
        drawRect(spec, padX, barY, barW, barH, 1.0, 1.0, 1.0, 0.12)
        drawRect(spec, padX, barY, barW * pct, barH, accentR, accentG, accentB, 0.95)

        resetTextState()
        return
    end

    -- STATE 2: IDLE (BEFORE FIRST SAMPLE) — SHOW CLEAR LIVE AIM TARGET & ACTION
    if not spec.hasReading then
        drawKeyValueRow(padX, rightX, divY - 0.022 * uiScale, fsSmall,
            getL10n("rhm_probe_lbl_aim", "Target"), spec.aimTargetText, 0.96, 0.98, 1.0)

        local hintKey = isSoil and "rhm_probe_hint_soil" or "rhm_probe_hint_grain"
        local hintFb = isSoil and "Press LMB to insert soil probe" or "Press LMB to sample crop, swath, or trailer"
        drawRect(spec, padX, cardY + 0.010 * uiScale, cardW - 0.022 * uiScale, 0.024 * uiScale, accentR, accentG, accentB, 0.16)
        drawRect(spec, padX, cardY + 0.010 * uiScale, 0.0025 * uiScale, 0.024 * uiScale, accentR, accentG, accentB, 0.95)
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextBold(true)
        setTextColor(0.95, 0.97, 0.98, 1.0)
        renderText(padX + 0.007 * uiScale, cardY + 0.017 * uiScale, fsTiny, getL10n(hintKey, hintFb))

        resetTextState()
        return
    end

    local r = spec.reading

    -- STATE 3: INVALID / NO CROP DETECTED ON GRAIN METER
    if not r.valid then
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextBold(true)
        setTextColor(0.98, 0.78, 0.24, 1.0)
        renderText(padX, divY - 0.022 * uiScale, fsSmall, r.title)

        setTextBold(false)
        setTextColor(0.76, 0.80, 0.84, 0.95)
        renderText(padX, divY - 0.042 * uiScale, fsTiny, r.forecastText)

        drawKeyValueRow(padX, rightX, cardY + 0.014 * uiScale, fsTiny,
            getL10n("rhm_probe_lbl_aim", "Target"), spec.aimTargetText, 0.88, 0.92, 0.95)

        resetTextState()
        return
    end

    -- STATE 4: FULL STRUCTURED TELEMETRY CARD
    local sr, sg, sb = getSeverityColor(r.severity)

    -- Hero Value + Status Badge
    local heroY = divY - 0.032 * uiScale
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(sr, sg, sb, 1.0)
    renderText(padX, heroY, 0.023 * uiScale, string.format("%.1f%%", r.primaryPct))

    setTextBold(false)
    setTextColor(0.72, 0.76, 0.80, 0.95)
    renderText(padX + 0.068 * uiScale, heroY + 0.004 * uiScale, fsTiny, r.primaryLabel)

    -- Right-aligned colored status badge pill
    local badgeW = 0.062 * uiScale
    local badgeH = 0.019 * uiScale
    drawRect(spec, rightX - badgeW, heroY + 0.001 * uiScale, badgeW, badgeH, sr, sg, sb, 0.22)
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(true)
    setTextColor(sr, sg, sb, 1.0)
    renderText(rightX - badgeW * 0.5, heroY + 0.0055 * uiScale, fsTiny, r.statusBadge)

    -- Visual Moisture Gauge Bar with Safe Limit vertical tick mark
    local gaugeW = cardW - 0.022 * uiScale
    local gaugeH = 0.006 * uiScale
    local gaugeY = heroY - 0.014 * uiScale
    local minScale = isSoil and 10.0 or 5.0
    local maxScale = isSoil and 42.0 or 35.0
    local valFrac = math.max(0.0, math.min(1.0, (r.primaryPct - minScale) / (maxScale - minScale)))
    local limFrac = math.max(0.0, math.min(1.0, (r.limitPct - minScale) / (maxScale - minScale)))

    drawRect(spec, padX, gaugeY, gaugeW, gaugeH, 1.0, 1.0, 1.0, 0.12)
    drawRect(spec, padX, gaugeY, gaugeW * valFrac, gaugeH, sr, sg, sb, 0.95)
    -- Crisp white Safe Limit marker tick
    drawRect(spec, padX + gaugeW * limFrac - 0.001 * uiScale, gaugeY - 0.002 * uiScale, 0.002 * uiScale, gaugeH + 0.004 * uiScale, 1.0, 1.0, 1.0, 0.95)

    -- Structured Key-Value Rows
    local rowY = gaugeY - 0.020 * uiScale
    local rowStep = 0.0185 * uiScale

    local trSign = (r.trendPerHour >= 0) and "+" or ""
    local limitAndTrend = string.format("<= %.1f%%  (%s%.1f%%/h)", r.limitPct, trSign, r.trendPerHour)

    if isSoil then
        drawKeyValueRow(padX, rightX, rowY, fsSmall, getL10n("rhm_probe_lbl_location", "Location"), r.title, 1.0, 1.0, 1.0)
        rowY = rowY - rowStep
        drawKeyValueRow(padX, rightX, rowY, fsSmall, getL10n("rhm_probe_lbl_limit_trend", "Safe / Trend"), limitAndTrend, 0.88, 0.92, 0.95)
        rowY = rowY - rowStep
        local dragR, dragG, dragB = (r.dragPct > 15) and 0.98 or 0.95, (r.dragPct > 15) and 0.52 or 0.96, (r.dragPct > 15) and 0.10 or 0.97
        drawKeyValueRow(padX, rightX, rowY, fsSmall, getL10n("rhm_probe_lbl_drag", "Root Share Drag"), string.format("+%.0f%%", r.dragPct), dragR, dragG, dragB)
        rowY = rowY - rowStep
        drawKeyValueRow(padX, rightX, rowY, fsSmall, getL10n("rhm_probe_lbl_micro", "Microclimate"), r.microText, 0.85, 0.90, 0.94)
        rowY = rowY - rowStep
        drawKeyValueRow(padX, rightX, rowY, fsSmall, getL10n("rhm_probe_lbl_window", "Drying Window"), r.forecastText, 0.28, 0.82, 0.96)
    else
        drawKeyValueRow(padX, rightX, rowY, fsSmall, getL10n("rhm_probe_lbl_crop", "Crop"), r.title, 1.0, 1.0, 1.0)
        rowY = rowY - rowStep
        drawKeyValueRow(padX, rightX, rowY, fsSmall, getL10n("rhm_probe_lbl_limit_trend", "Safe / Trend"), limitAndTrend, 0.88, 0.92, 0.95)
        rowY = rowY - rowStep
        drawKeyValueRow(padX, rightX, rowY, fsSmall, getL10n("rhm_probe_lbl_dew", "Straw / Dew"), r.strawText, 0.90, 0.94, 0.96)
        rowY = rowY - rowStep
        drawKeyValueRow(padX, rightX, rowY, fsSmall, getL10n("rhm_probe_lbl_micro", "Microclimate"), r.microText, 0.85, 0.90, 0.94)
        rowY = rowY - rowStep
        drawKeyValueRow(padX, rightX, rowY, fsSmall, getL10n("rhm_probe_lbl_window", "Drying Window"), r.forecastText, 0.28, 0.82, 0.96)
    end

    -- Bottom Recommendation Strip (colored left bar + translucent tint)
    local pillY = cardY + 0.024 * uiScale
    local pillH = 0.022 * uiScale
    drawRect(spec, padX, pillY, cardW - 0.022 * uiScale, pillH, sr, sg, sb, 0.14)
    drawRect(spec, padX, pillY, 0.0025 * uiScale, pillH, sr, sg, sb, 0.95)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(sr, sg, sb, 1.0)
    renderText(padX + 0.006 * uiScale, pillY + 0.006 * uiScale, fsTiny, r.adviceText)

    -- Compact footer: live aim target for next sample
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(false)
    setTextColor(0.58, 0.62, 0.66, 0.90)
    renderText(padX, cardY + 0.008 * uiScale, 0.0092 * uiScale, string.format("[LMB] %s: %s",
        getL10n("rhm_probe_lbl_aim", "Target"), spec.aimTargetText))

    resetTextState()
end
