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

local function resolveMachineTypeForCrop(cropName, mSys, isPickup)
    if mSys ~= nil and mSys.resolveMachineTypeForCrop ~= nil and cropName ~= nil then
        return mSys:resolveMachineTypeForCrop(cropName, isPickup)
    end
    if cropName ~= nil then
        local upper = string.upper(cropName)
        if RHM_MoistureSystem ~= nil and RHM_MoistureSystem.CROP_PROFILES ~= nil then
            local prof = RHM_MoistureSystem.CROP_PROFILES[upper]
            if prof ~= nil then
                if prof.mode == RHM_MoistureSystem.MODE_SOIL then
                    return "root"
                elseif prof.mode == RHM_MoistureSystem.MODE_FORAGE or prof.mode == RHM_MoistureSystem.MODE_WINDROW then
                    return "forage"
                elseif prof.mode == RHM_MoistureSystem.MODE_SURFACE then
                    return "specialty"
                end
            end
        end
        if RHM_CombineSettingsDatabase ~= nil and RHM_CombineSettingsDatabase.crops ~= nil then
            local dbCrop = RHM_CombineSettingsDatabase.crops[upper]
            if dbCrop ~= nil and dbCrop.machineType ~= nil then
                return dbCrop.machineType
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

local FALLBACK_BG    = { 0.0097, 0.0097, 0.0097, 0.82 }
local FALLBACK_GREEN = { 0.24, 0.46, 0.00, 1.0 }
local FALLBACK_AMBER = { 1.00, 0.43, 0.00, 1.0 }

-- Authentic FS25 linear-space palette (matching HUD.COLOR & RHM_CombineCalibrationGUI)
local function getNativePalette()
    local active = (HUD ~= nil and HUD.COLOR ~= nil and HUD.COLOR.ACTIVE)
    local avail  = (HUD ~= nil and HUD.COLOR ~= nil and HUD.COLOR.AVAILABLE)
    local bg     = (HUD ~= nil and HUD.COLOR ~= nil and HUD.COLOR.BACKGROUND)
    return bg or FALLBACK_BG,
           active or FALLBACK_GREEN,
           avail or FALLBACK_AMBER
end

local function getSeverityColor(severity)
    local _, green, amber = getNativePalette()
    if severity == 3 then
        -- Authentic FS25 alert crimson (linear space)
        return 0.78, 0.06, 0.06
    elseif severity == 2 then
        -- Clean rich FS25 warning orange (linear space)
        return 0.95, 0.28, 0.02
    elseif severity == 1 then
        -- Authentic FS25 HUD.COLOR.AVAILABLE amber-gold
        return amber[1], amber[2], amber[3]
    end
    -- Authentic FS25 HUD.COLOR.ACTIVE green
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
    xmlSchema:register(XMLValueType.NODE_INDEX, "handTool.rhmMoistureProbe#lcdNode", "3D LCD readout text anchor node")
    xmlSchema:register(XMLValueType.NODE_INDEX, "handTool.rhmMoistureProbe#lidNode", "Optional animated screw-down grinding lid node")
    SoundManager.registerSampleXMLPaths(xmlSchema, "handTool.rhmMoistureProbe.sounds", "scan")
    SoundManager.registerSampleXMLPaths(xmlSchema, "handTool.rhmMoistureProbe.sounds", "complete")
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
    SpecializationUtil.registerFunction(handToolType, "updateLidPose", RHM_HandToolMoistureMeter.updateLidPose)
    SpecializationUtil.registerFunction(handToolType, "drawProbeLcd3D", RHM_HandToolMoistureMeter.drawProbeLcd3D)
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
    spec.lcdNode = xmlFile:getValue("handTool.rhmMoistureProbe#lcdNode", nil, self.components, self.i3dMappings)
    spec.lidNode = xmlFile:getValue("handTool.rhmMoistureProbe#lidNode", nil, self.components, self.i3dMappings)

    spec.lidClosedX, spec.lidClosedY, spec.lidClosedZ = 0, 0.056, 0.0375
    if spec.lidNode ~= nil and entityExists(spec.lidNode) then
        spec.lidClosedX, spec.lidClosedY, spec.lidClosedZ = getTranslation(spec.lidNode)
    end
    -- Open idle lid pose: lifted off the threaded spindle & swung gently to upper-left so steel grinding chamber is visible
    spec.lidOpenX = spec.lidClosedX - 0.044
    spec.lidOpenY = spec.lidClosedY + 0.044
    spec.lidOpenZ = spec.lidClosedZ + 0.028
    spec.lidOpenRx = math.rad(-26.0)
    spec.lidOpenRy = math.rad(16.0)
    spec.lidOpenRz = math.rad(26.0)
    spec.lidReopenState = 0 -- 0=open/idle, 1=holding closed post-scan, 2=unscrewing back to open
    spec.lidReopenElapsedMs = 0
    spec.lidHoldDurationMs = 450
    spec.lidUnscrewDurationMs = 780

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

    -- Load RHM native 9-slice atlas, icon overlays & audible 2D probe cues
    spec.samples = {}
    spec.completeBeepTimerMs = 0

    if self.isClient then
        local baseDir = self.baseDirectory or modDirectory
        local atlasPath = baseDir .. "textures/rhm_atlas.dds"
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

        if g_soundManager ~= nil and g_soundManager.loadSample2DFromXML ~= nil then
            spec.samples.scan = g_soundManager:loadSample2DFromXML(xmlFile, "handTool.rhmMoistureProbe.sounds", "scan", baseDir, 0, AudioGroup.VEHICLE)
            spec.samples.complete = g_soundManager:loadSample2DFromXML(xmlFile, "handTool.rhmMoistureProbe.sounds", "complete", baseDir, 1, AudioGroup.VEHICLE)
        end
    end
end

function RHM_HandToolMoistureMeter:onDelete()
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    if g_soundManager ~= nil and spec.samples ~= nil then
        g_soundManager:deleteSamples(spec.samples)
        spec.samples = nil
    end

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
    spec.lidReopenState = 0
    spec.lidReopenElapsedMs = 0
    spec.aimTimerMs = 250 -- refresh live aim target immediately
    self:updateLidPose(spec, 0.0) -- start cleanly open showing steel grinding chamber
end

function RHM_HandToolMoistureMeter:onHeldEnd()
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    spec.isHeldLocal = false
    spec.isScanning = false
    spec.scanElapsedMs = 0
    spec.lidReopenState = 0
    spec.lidReopenElapsedMs = 0
    spec.completeBeepTimerMs = 0

    if g_soundManager ~= nil and spec.samples ~= nil then
        if spec.samples.scan ~= nil then
            g_soundManager:stopSample(spec.samples.scan)
        end
        if spec.samples.complete ~= nil then
            g_soundManager:stopSample(spec.samples.complete)
        end
    end

    if self.graphicalNode ~= nil and entityExists(self.graphicalNode) then
        setTranslation(self.graphicalNode, spec.origPosX, spec.origPosY, spec.origPosZ)
        setRotation(self.graphicalNode, spec.origRotX, spec.origRotY, spec.origRotZ)
    end
    self:updateLidPose(spec, 1.0) -- seat lid neatly closed when stowed away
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
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    if g_soundManager ~= nil and spec.samples ~= nil then
        if isComplete then
            if spec.samples.scan ~= nil then
                g_soundManager:stopSample(spec.samples.scan, 0, 0.06)
            end
            if spec.samples.complete ~= nil then
                g_soundManager:stopSample(spec.samples.complete)
                g_soundManager:playSample(spec.samples.complete)
                -- Gate the beep into a crisp digital instrument chirp
                spec.completeBeepTimerMs = (spec.mode == "soil") and 200 or 175
                return
            end
        else
            if spec.samples.complete ~= nil then
                g_soundManager:stopSample(spec.samples.complete)
                spec.completeBeepTimerMs = 0
            end
            if spec.samples.scan ~= nil then
                g_soundManager:playSample(spec.samples.scan)
            end
        end
    end

    if g_gui ~= nil and g_gui.soundPlayer ~= nil and GuiSoundPlayer ~= nil and GuiSoundPlayer.SOUND_SAMPLES ~= nil then
        local sampleKey = GuiSoundPlayer.SOUND_SAMPLES.CLICK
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
    spec.lidReopenState = 0
    spec.lidReopenElapsedMs = 0
    self:playProbeSound(false)
end

-- ----------------------------------------------------------------------------
-- SCREW-DOWN GRINDING LID KINEMATICS (t: 0.0 = open poised, 1.0 = screwed tight)
-- ----------------------------------------------------------------------------

function RHM_HandToolMoistureMeter:updateLidPose(spec, t)
    if spec.lidNode == nil or not entityExists(spec.lidNode) then
        return
    end
    local p = math.max(0.0, math.min(1.0, t or 0.0))
    local engageZ = spec.lidClosedZ + 0.022 -- top of threaded chrome spindle

    if p <= 0.25 then
        -- Stage 1 (0..25%): Glide smoothly from open side pose onto top of center spindle
        local s = p / 0.25
        s = s * s * (3.0 - 2.0 * s) -- smoothstep
        local lx = spec.lidOpenX + (spec.lidClosedX - spec.lidOpenX) * s
        local ly = spec.lidOpenY + (spec.lidClosedY - spec.lidOpenY) * s
        local lz = spec.lidOpenZ + (engageZ - spec.lidOpenZ) * s
        local rx = spec.lidOpenRx * (1.0 - s)
        local ry = spec.lidOpenRy * (1.0 - s)
        local rz = spec.lidOpenRz * (1.0 - s)
        setTranslation(spec.lidNode, lx, ly, lz)
        setRotation(spec.lidNode, rx, ry, rz)
    else
        -- Stage 2 (25..100%): Spin 2 full clockwise rotations (720 deg) while threading down onto chamber!
        local s = (p - 0.25) / 0.75
        local smoothS = s * s * (3.0 - 2.0 * s)
        local lz = engageZ + (spec.lidClosedZ - engageZ) * smoothS
        local spinAngle = -math.pi * 4.0 * smoothS -- 2 full clockwise turns around +Z spindle
        setTranslation(spec.lidNode, spec.lidClosedX, spec.lidClosedY, lz)
        setRotation(spec.lidNode, 0.0, 0.0, spinAngle)
    end
end

-- ----------------------------------------------------------------------------
-- UPDATE (LIVE AIM PREVIEW + SCAN & LID ANIMATION, ZERO ALLOCATIONS)
-- ----------------------------------------------------------------------------

function RHM_HandToolMoistureMeter:onUpdate(dt)
    local spec = self[SPEC_NAME]
    if spec == nil or not spec.isHeldLocal then
        return
    end

    -- Auto-cutoff for short digital confirmation chirp
    if spec.completeBeepTimerMs > 0 then
        spec.completeBeepTimerMs = spec.completeBeepTimerMs - dt
        if spec.completeBeepTimerMs <= 0 then
            spec.completeBeepTimerMs = 0
            if g_soundManager ~= nil and spec.samples ~= nil and spec.samples.complete ~= nil then
                g_soundManager:stopSample(spec.samples.complete, 0, 0.04)
            end
        end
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
                -- Subtle grinding torque vibration while screwing the lid down (22%..90%)
                local grindEnv = (progress > 0.22 and progress < 0.90) and math.sin(((progress - 0.22) / 0.68) * math.pi) or 0.0
                local vib = math.sin(progress * math.pi * 10.0) * 0.0032 * grindEnv
                setTranslation(self.graphicalNode, spec.origPosX + vib, spec.origPosY + 0.008 * wave, spec.origPosZ)
                setRotation(self.graphicalNode, spec.origRotX - 0.04 * wave, spec.origRotY, spec.origRotZ + vib * 4.0)
            end
        end

        -- Drive screw-down lid closure smoothly across 0..90% of scan, clamped tight at 90..100%
        if spec.lidNode ~= nil then
            local lidT = math.min(1.0, progress / 0.90)
            self:updateLidPose(spec, lidT)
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
            -- Hold lid closed briefly, then auto-unscrew back open to expose steel chamber
            if spec.lidNode ~= nil then
                self:updateLidPose(spec, 1.0)
                spec.lidReopenState = 1
                spec.lidReopenElapsedMs = 0
            end
        end
    elseif spec.lidNode ~= nil and spec.lidReopenState > 0 then
        spec.lidReopenElapsedMs = spec.lidReopenElapsedMs + dt
        if spec.lidReopenState == 1 then
            if spec.lidReopenElapsedMs >= spec.lidHoldDurationMs then
                spec.lidReopenState = 2
                spec.lidReopenElapsedMs = 0
            end
        elseif spec.lidReopenState == 2 then
            local p = math.min(1.0, spec.lidReopenElapsedMs / spec.lidUnscrewDurationMs)
            self:updateLidPose(spec, 1.0 - p)
            if p >= 1.0 then
                spec.lidReopenState = 0
                spec.lidReopenElapsedMs = 0
            end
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
        raycastClosest(px, py, pz, dx, dy, dz, spec.maxDistance, "raycastCallback", spec, RAYCAST_MASK)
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
                    spec.aimTargetText = string.format("%s (%s)", ft, getL10n("rhm_probe_src_bale", "Bale"))
                    return
                end
            end
        end
    end

    if FSDensityMapUtil ~= nil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos ~= nil then
        local fruitIdx = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(tx, tz)
        if fruitIdx ~= nil and fruitIdx ~= FruitType.UNKNOWN and g_fruitTypeManager ~= nil then
            local fruitDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitIdx)
            if fruitDesc ~= nil then
                local cname = (fruitDesc.title ~= nil and fruitDesc.title ~= "" and fruitDesc.title)
                    or (fruitDesc.fillType ~= nil and (fruitDesc.fillType.title or fruitDesc.fillType.name))
                    or fruitDesc.name
                if cname ~= nil and cname ~= "" then
                    if flId > 0 then
                        spec.aimTargetText = string.format("%s (%s #%d)", cname, getL10n("rhm_probe_field_prefix", "Field"), flId)
                    else
                        spec.aimTargetText = cname
                    end
                    return
                end
            end
        end
    end

    if DensityMapHeightUtil ~= nil and DensityMapHeightUtil.getFillTypeAtLine ~= nil then
        local ftIdx = DensityMapHeightUtil.getFillTypeAtLine(tx, ty + 0.6, tz, tx, ty - 0.6, tz, 0.35)
        if ftIdx ~= nil and ftIdx ~= FillType.UNKNOWN then
            local _, ft = resolveCropFillInfo(ftIdx)
            if ft ~= nil then
                spec.aimTargetText = string.format("%s (%s)", ft, getL10n("rhm_probe_src_windrow", "Windrow"))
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
    local fieldPrefixUpper = string.upper(getL10n("rhm_probe_field_prefix", "Field"))
    local sourceTag = fieldPrefixUpper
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
                sourceTag = string.upper(getL10n("rhm_probe_src_combine", "COMBINE"))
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
                                if sourceTag ~= string.upper(getL10n("rhm_probe_src_combine", "COMBINE")) then
                                    sourceTag = string.upper(getL10n("rhm_probe_src_trailer", "TRAILER"))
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
                    sourceTag = string.upper(getL10n("rhm_probe_src_bale", "BALE"))
                end
            end
        end
    end

    -- 2) Standing crop at world pos (prefer fruitDesc.name so modded forage/special crops like GREENRYE/POPLAR keep exact identity)
    if cropName == nil and FSDensityMapUtil ~= nil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos ~= nil then
        local fruitIdx = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(tx, tz)
        if fruitIdx ~= nil and fruitIdx ~= FruitType.UNKNOWN and g_fruitTypeManager ~= nil then
            local fruitDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitIdx)
            if fruitDesc ~= nil then
                cropName = (fruitDesc.name ~= nil and fruitDesc.name ~= "") and fruitDesc.name
                    or (fruitDesc.fillType ~= nil and fruitDesc.fillType.name) or nil
                cropTitle = (fruitDesc.title ~= nil and fruitDesc.title ~= "") and fruitDesc.title
                    or (fruitDesc.fillType ~= nil and (fruitDesc.fillType.title or fruitDesc.fillType.name))
                    or cropName
                if cropName ~= nil then
                    sourceTag = (r.fieldId > 0) and string.format("%s #%d", fieldPrefixUpper, r.fieldId) or fieldPrefixUpper
                end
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
                sourceTag = string.upper(getL10n("rhm_probe_src_windrow", "WINDROW"))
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

    local machineType = resolveMachineTypeForCrop(cropName, mSys, isPickup)
    local sample = nil
    local forecast = nil

    if mSys ~= nil then
        sample = mSys:sampleInto(spec._sample, tx, tz, cropName, machineType, isPickup)
        forecast = mSys:getHarvestWindowForecast(tx, tz, cropName, machineType, isPickup)
    end

    local mMode = sample and sample.moistureMode or RHM_MoistureSystem.MODE_GRAIN
    local isSoilCrop = (mMode == RHM_MoistureSystem.MODE_SOIL)

    -- Subterranean root crops (potato, sugarbeet, carrot, onion, etc.) cannot be measured in a grain cup:
    -- direct the operator cleanly to RHM TerraProbe S1 (Soil Probe) without showing fake grain readings.
    if isSoilCrop then
        r.valid = false
        r.title = cropTitle or cropName
        r.sourceTag = sourceTag
        r.statusBadge = getL10n("rhm_probe_badge_soil_only", "SOIL ONLY")
        r.primaryPct = 0.0
        r.limitPct = 0.0
        r.strawPct = 0.0
        r.trendPerHour = 0.0
        r.microText = "--"
        r.forecastText = getL10n("rhm_probe_use_soil_probe", "Root crop: check with Soil Probe")
        r.adviceText = ""
        r.severity = 1
        return
    end

    local primaryPct = overrideMoisture or (sample and sample.primaryMoisturePct) or 13.5
    local limitPct = (sample and sample.moistureLimitPct) or 14.5
    local strawPct = (sample and sample.strawWetnessPct) or 0.0
    local strawRatio = (sample and sample.strawWetnessRatio) or 0.0

    r.valid = true
    r.title = cropTitle or cropName
    r.sourceTag = sourceTag
    r.primaryPct = primaryPct
    r.limitPct = limitPct
    if mMode == RHM_MoistureSystem.MODE_FORAGE or mMode == RHM_MoistureSystem.MODE_WINDROW then
        r.primaryLabel = getL10n("rhm_probe_unit_forage", "FORAGE MOISTURE")
    elseif mMode == RHM_MoistureSystem.MODE_SURFACE then
        r.primaryLabel = getL10n("rhm_probe_unit_crop", "CROP MOISTURE")
    else
        r.primaryLabel = getL10n("rhm_probe_unit_grain", "GRAIN MOISTURE")
    end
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
    if excess > 3.5 then
        r.adviceText = getL10n("rhm_probe_adv_wait", "Too wet - wait for drying window")
        r.statusBadge = getL10n("rhm_probe_badge_too_wet", "TOO WET")
        r.severity = 3
    elseif excess > 0.5 then
        r.adviceText = getL10n("rhm_probe_adv_tune", "Damp - tune Green Zone / slow down")
        r.statusBadge = getL10n("rhm_probe_badge_damp", "DAMP")
        r.severity = 2
    elseif strawRatio > 0.55 then
        r.adviceText = getL10n("rhm_probe_adv_dew", "Heavy dew on straw - avoid chopping")
        r.statusBadge = getL10n("rhm_probe_badge_heavy_dew", "HEAVY DEW")
        r.severity = 1
    else
        r.adviceText = getL10n("rhm_probe_adv_optimal", "Optimal harvest moisture")
        r.statusBadge = getL10n("rhm_probe_badge_optimal", "OPTIMAL")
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

    -- Use the actual root crop standing at (tx, tz) if present (so Potato shows 20%, Sugarbeet 22%, Onion 18.5%)
    local soilRefCrop = "SUGARBEET"
    if FSDensityMapUtil ~= nil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos ~= nil and g_fruitTypeManager ~= nil then
        local fruitIdx = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(tx, tz)
        if fruitIdx ~= nil and fruitIdx ~= FruitType.UNKNOWN then
            local fruitDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitIdx)
            local fName = fruitDesc and ((fruitDesc.name ~= nil and fruitDesc.name ~= "" and fruitDesc.name)
                or (fruitDesc.fillType ~= nil and fruitDesc.fillType.name)) or nil
            if fName ~= nil and mSys ~= nil and mSys.resolveCropProfile ~= nil then
                local fProf = mSys:resolveCropProfile(fName, "root", false)
                if fProf ~= nil and fProf.mode == RHM_MoistureSystem.MODE_SOIL then
                    soilRefCrop = fName
                end
            end
        end
    end

    local sample = nil
    local forecast = nil
    if mSys ~= nil then
        sample = mSys:sampleInto(spec._sample, tx, tz, soilRefCrop, "root", false)
        forecast = mSys:getHarvestWindowForecast(tx, tz, soilRefCrop, "root", false)
    end

    local soilPct = (sample and sample.soilMoisturePct) or 19.0
    local limitPct = (sample and sample.moistureLimitPct) or 22.0
    local soilState = (sample and sample.soilState) or "optimal"
    local soilTypeIdx = (sample and sample.soilTypeIdx) or 3
    local excess = math.max(0.0, soilPct - limitPct)
    -- Matches RHM_LoadCalculator pSoil wetSoilFactor 1:1 (2.5% drag per +1% soil moisture above limit, capped at +35%)
    local dragPct = math.min(35.0, excess * 2.5)

    local fieldPrefixUpper = string.upper(getL10n("rhm_probe_field_prefix", "Field"))
    r.soilTypeText = getL10n(SOIL_TYPE_LABELS[soilTypeIdx] or "rhm_probe_soiltype_loam", "Loam")
    r.title = (r.fieldId > 0)
        and string.format("%s #%d (%s)", getL10n("rhm_probe_field_prefix", "Field"), r.fieldId, r.soilTypeText)
        or string.format("%s (%s)", getL10n("rhm_probe_topsoil", "Topsoil"), r.soilTypeText)
    r.sourceTag = (r.fieldId > 0) and string.format("%s #%d", fieldPrefixUpper, r.fieldId) or string.upper(getL10n("rhm_probe_badge_soil", "SOIL"))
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
        r.statusBadge = getL10n("rhm_probe_badge_muddy", "MUDDY")
        r.severity = 3
    elseif soilState == "sticky" or soilPct > limitPct then
        r.adviceText = getL10n("rhm_probe_soil_sticky", "Sticky soil - open root cleaner turbines")
        r.statusBadge = getL10n("rhm_probe_badge_sticky", "STICKY")
        r.severity = 2
    elseif soilState == "dry" then
        r.adviceText = getL10n("rhm_probe_soil_dry", "Dry firm ground - easy digging")
        r.statusBadge = getL10n("rhm_probe_badge_dry", "DRY")
        r.severity = 0
    else
        r.adviceText = getL10n("rhm_probe_soil_optimal", "Optimal soil moisture for root harvest")
        r.statusBadge = getL10n("rhm_probe_badge_optimal", "OPTIMAL")
        r.severity = 0
    end
end

-- ----------------------------------------------------------------------------
-- LIVE 3D BACKLIT LCD DISPLAY (RENDERS REAL-TIME READING DIRECTLY ON PROBE MESH)
-- ----------------------------------------------------------------------------

function RHM_HandToolMoistureMeter:drawProbeLcd3D(spec)
    if renderText3D == nil or spec.lcdNode == nil or not entityExists(spec.lcdNode) then
        return
    end

    local isSoil = (spec.mode == "soil")
    local topStr = "--.-%"
    local subStr = getL10n("rhm_probe_lcd_ready", "READY")
    -- Both ProGrain M1 & TerraProbe S1 v2 use vivid green backlit LCDs -> crisp dark LCD ink!
    local cr, cg, cb = 0.04, 0.09, 0.03
    local subR, subG, subB = 0.06, 0.14, 0.05

    if spec.isScanning then
        local phase = math.floor((spec.scanElapsedMs or 0) / 280) % 3
        topStr = (phase == 0 and "SCAN.") or ((phase == 1 and "SCAN..") or "SCAN...")
        subStr = isSoil and getL10n("rhm_probe_badge_soil", "SOIL") or getL10n("rhm_probe_badge_grain", "GRAIN")
    elseif spec.hasReading then
        local r = spec.reading
        if r.valid then
            topStr = string.format("%.1f%%", r.primaryPct)
            local labelSrc = isSoil and r.statusBadge or (r.title or "")
            if #labelSrc > 9 then
                labelSrc = string.sub(labelSrc, 1, 9)
            end
            subStr = string.upper(labelSrc)
            if r.severity == 3 then
                cr, cg, cb = 0.52, 0.02, 0.02
            elseif r.severity == 2 then
                cr, cg, cb = 0.36, 0.12, 0.01
            else
                cr, cg, cb = 0.03, 0.08, 0.02
            end
        else
            topStr = "----"
            subStr = (r.statusBadge ~= "" and r.statusBadge) or "--"
            if #subStr > 9 then
                subStr = string.sub(subStr, 1, 9)
            end
        end
    end

    local rx, ry, rz = getWorldRotation(spec.lcdNode)
    local topOffY = isSoil and 0.0028 or 0.0024
    local subOffY = isSoil and -0.0068 or -0.0046
    local topSize = isSoil and 0.0082 or 0.0078
    local subSize = isSoil and 0.0042 or 0.0044

    local tx, ty, tz = localToWorld(spec.lcdNode, 0, topOffY, 0)
    local bx, by, bz = localToWorld(spec.lcdNode, 0, subOffY, 0)

    if setTextDepthTestEnabled ~= nil then
        setTextDepthTestEnabled(true)
    end
    setTextAlignment(RenderText.ALIGN_CENTER)
    if setTextVerticalAlignment ~= nil and RenderText.VERTICAL_ALIGN_MIDDLE ~= nil then
        setTextVerticalAlignment(RenderText.VERTICAL_ALIGN_MIDDLE)
    end
    setTextBold(true)
    setTextColor(cr, cg, cb, 1.0)
    renderText3D(tx, ty, tz, rx, ry, rz, topSize, topStr)

    setTextBold(false)
    setTextColor(subR, subG, subB, 0.95)
    renderText3D(bx, by, bz, rx, ry, rz, subSize, subStr)

    if setTextDepthTestEnabled ~= nil then
        setTextDepthTestEnabled(false)
    end
    resetTextState()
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
    self:drawProbeLcd3D(spec)
    self:drawProbeHud(spec)
end

local function drawShadowedText(x, y, fs, text, r, g, b, a, align, bold)
    local pxX = g_pixelSizeX or (1 / 1920)
    local pxY = g_pixelSizeY or (1 / 1080)
    setTextAlignment(align or RenderText.ALIGN_LEFT)
    setTextBold(bold == true)
    setTextColor(0.0, 0.0, 0.0, 0.85)
    renderText(x + pxX, y - pxY, fs, text)
    setTextColor(r, g, b, a or 1.0)
    renderText(x, y, fs, text)
end

local function drawRectOutline(spec, x, y, w, h, r, g, b, a)
    local pxW = g_pixelSizeX or (1 / 1920)
    local pxH = g_pixelSizeY or (1 / 1080)
    drawRect(spec, x, y, w, pxH, r, g, b, a)
    drawRect(spec, x, y + h - pxH, w, pxH, r, g, b, a)
    drawRect(spec, x, y, pxW, h, r, g, b, a)
    drawRect(spec, x + w - pxW, y, pxW, h, r, g, b, a)
end

local function drawKeyValueRow(spec, padX, rightX, y, fs, label, value, vr, vg, vb, drawSep, rowW)
    if drawSep then
        local pxH = g_pixelSizeY or (1 / 1080)
        drawRect(spec, padX, y + fs * 1.15, rowW, pxH, 1.0, 1.0, 1.0, 0.07)
    end

    drawShadowedText(padX, y, fs, label, 0.80, 0.81, 0.82, 1.0, RenderText.ALIGN_LEFT, false)
    drawShadowedText(rightX, y, fs, value, vr or 1.0, vg or 1.0, vb or 1.0, 1.0, RenderText.ALIGN_RIGHT, true)
end

function RHM_HandToolMoistureMeter:drawProbeHud(spec)
    local uiScale = (g_gameSettings ~= nil and g_gameSettings:getValue("uiScale")) or 1.0
    local isSoil = (spec.mode == "soil")
    local hasData = spec.hasReading and not spec.isScanning

    local cardW = 0.234 * uiScale
    local cardH = (hasData and (spec.reading.valid and 0.274 or 0.146) or 0.118) * uiScale
    local cardX = 0.988 - cardW
    -- Elevated cleanly above FIELD INFO + PRECISION FARMING even when Weed/Lime rows expand it
    local cardY = 0.278 * uiScale

    local pxW = g_pixelSizeX or (1 / 1920)
    local pxH = g_pixelSizeY or (1 / 1080)

    -- Exact 1:1 native FS25 HUD.COLOR.BACKGROUND (identical transparency & tone to FIELD INFO & RHMDraggableHUD)
    local nativeBg, nativeGreen, nativeAmber = getNativePalette()
    local bgR = nativeBg[1] or 0.0097
    local bgG = nativeBg[2] or 0.0097
    local bgB = nativeBg[3] or 0.0097
    local bgA = nativeBg[4] or 0.75
    drawRoundedPanel(spec, cardX, cardY, cardW, cardH, bgR, bgG, bgB, bgA)

    -- Subtle top instrument accent strip matching native FS25 green / amber
    local accentR, accentG, accentB = nativeAmber[1], nativeAmber[2], nativeAmber[3]
    if isSoil then
        accentR, accentG, accentB = nativeGreen[1], nativeGreen[2], nativeGreen[3]
    end
    drawRect(spec, cardX + 4 * pxW, cardY + cardH - 2 * pxH, cardW - 8 * pxW, 2 * pxH, accentR, accentG, accentB, 0.92)

    resetTextState()

    local padX = cardX + 0.012 * uiScale
    local rightX = cardX + cardW - 0.012 * uiScale
    local innerW = cardW - 0.024 * uiScale
    local topY = cardY + cardH - 0.027 * uiScale

    -- Header icon (from rhm_atlas.dds) + Title
    local iconH = 0.019 * uiScale
    local iconW = iconH / (g_screenAspectRatio or (16 / 9))
    if spec.headerIconOverlay ~= nil then
        spec.headerIconOverlay:setPosition(padX, topY - 0.003 * uiScale)
        spec.headerIconOverlay:setDimension(iconW, iconH)
        spec.headerIconOverlay:setColor(accentR, accentG, accentB, 1.0)
        spec.headerIconOverlay:render()
    end

    local titleStr = isSoil
        and getL10n("rhm_probe_hud_soil_title", "RHM TERRAPROBE S1")
        or getL10n("rhm_probe_hud_grain_title", "RHM PROGRAIN M1")
    drawShadowedText(padX + iconW + 0.006 * uiScale, topY, 0.0138 * uiScale, titleStr, 1.0, 1.0, 1.0, 1.0, RenderText.ALIGN_LEFT, true)

    -- Top-right source/mode badge
    local badgeTop = (hasData and spec.reading.sourceTag ~= "" and spec.reading.sourceTag)
        or (isSoil and getL10n("rhm_probe_badge_soil", "SOIL") or getL10n("rhm_probe_badge_grain", "GRAIN"))
    drawShadowedText(rightX, topY + 0.001 * uiScale, 0.0114 * uiScale, badgeTop, accentR, accentG, accentB, 1.0, RenderText.ALIGN_RIGHT, true)

    -- Header 1px subtle divider
    local divY = topY - 0.010 * uiScale
    drawRect(spec, padX, divY, innerW, pxH, 1.0, 1.0, 1.0, 0.12)

    local fsRow   = 0.0124 * uiScale
    local fsSmall = 0.0114 * uiScale
    local fsFoot  = 0.0106 * uiScale

    -- STATE 1: ACTIVE SCANNING PROGRESS BAR
    if spec.isScanning then
        local pct = math.min(1.0, spec.scanElapsedMs / spec.scanDurationMs)
        drawShadowedText(padX, divY - 0.024 * uiScale, fsRow, string.format("%s  (%s)",
            getL10n("rhm_probe_scanning", "Sampling..."), spec.aimTargetText), 0.96, 0.96, 0.96, 1.0, RenderText.ALIGN_LEFT, true)

        local barY = divY - 0.046 * uiScale
        local barH = 0.009 * uiScale
        drawRect(spec, padX, barY, innerW, barH, 1.0, 1.0, 1.0, 0.10)
        drawRect(spec, padX, barY, innerW * pct, barH, accentR, accentG, accentB, 1.0)

        resetTextState()
        return
    end

    -- STATE 2: IDLE (BEFORE FIRST SAMPLE) — SHOW CLEAR LIVE AIM TARGET & ACTION
    if not spec.hasReading then
        drawKeyValueRow(spec, padX, rightX, divY - 0.024 * uiScale, fsRow,
            getL10n("rhm_probe_lbl_aim", "Target"), spec.aimTargetText, 1.0, 1.0, 1.0, false, innerW)

        local hintKey = isSoil and "rhm_probe_hint_soil" or "rhm_probe_hint_grain"
        local hintFb = isSoil and "Press LMB to insert soil probe" or "Press LMB to sample crop, swath, or trailer"
        local hintY = cardY + 0.012 * uiScale
        local hintH = 0.026 * uiScale
        -- Clean neutral translucent strip with crisp left accent bar (matches FS25 glass tone)
        drawRect(spec, padX, hintY, innerW, hintH, bgR, bgG, bgB, 0.42)
        drawRect(spec, padX, hintY, 0.0025 * uiScale, hintH, accentR, accentG, accentB, 0.95)
        drawShadowedText(padX + 0.008 * uiScale, hintY + 0.0075 * uiScale, fsSmall, getL10n(hintKey, hintFb), 0.98, 0.98, 0.98, 1.0, RenderText.ALIGN_LEFT, true)

        resetTextState()
        return
    end

    local r = spec.reading

    -- STATE 3: INVALID / NO CROP DETECTED ON GRAIN METER
    if not r.valid then
        drawShadowedText(padX, divY - 0.025 * uiScale, fsRow, r.title, nativeAmber[1], nativeAmber[2], nativeAmber[3], 1.0, RenderText.ALIGN_LEFT, true)

        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextBold(false)
        setTextColor(0.84, 0.85, 0.86, 1.0)
        renderText(padX, divY - 0.048 * uiScale, fsSmall, r.forecastText)

        drawKeyValueRow(spec, padX, rightX, cardY + 0.016 * uiScale, fsSmall,
            getL10n("rhm_probe_lbl_aim", "Target"), spec.aimTargetText, 1.0, 1.0, 1.0, true, innerW)

        resetTextState()
        return
    end

    -- STATE 4: FULL STRUCTURED TELEMETRY CARD
    local sr, sg, sb = getSeverityColor(r.severity)

    -- Hero Value + Label + Sleek Dark-Backed Status Pill (matches RHM Calibration Tablet)
    local heroY = divY - 0.036 * uiScale
    drawShadowedText(padX, heroY, 0.027 * uiScale, string.format("%.1f%%", r.primaryPct), sr, sg, sb, 1.0, RenderText.ALIGN_LEFT, true)

    drawShadowedText(padX + 0.080 * uiScale, heroY + 0.005 * uiScale, 0.0110 * uiScale, r.primaryLabel, 0.84, 0.85, 0.86, 1.0, RenderText.ALIGN_LEFT, true)

    -- Refined status badge pill: neutral FS25 glass backing + crisp 1px severity border + bright severity text
    local badgeW = 0.066 * uiScale
    local badgeH = 0.021 * uiScale
    local badgeX = rightX - badgeW
    local badgeY = heroY + 0.001 * uiScale
    drawRect(spec, badgeX, badgeY, badgeW, badgeH, bgR, bgG, bgB, 0.48)
    drawRectOutline(spec, badgeX, badgeY, badgeW, badgeH, sr, sg, sb, 0.88)
    local badgeTextR, badgeTextG, badgeTextB = sr, sg, sb
    if r.severity == 3 then
        badgeTextR, badgeTextG, badgeTextB = 1.0, 0.36, 0.36
    end
    drawShadowedText(badgeX + badgeW * 0.5, heroY + 0.006 * uiScale, 0.0110 * uiScale, r.statusBadge, badgeTextR, badgeTextG, badgeTextB, 1.0, RenderText.ALIGN_CENTER, true)

    -- Visual Moisture Gauge Bar with Safe Limit vertical tick mark
    local gaugeH = 0.0065 * uiScale
    local gaugeY = heroY - 0.015 * uiScale
    local minScale = 5.0
    local maxScale = 32.0
    if r.limitPct > 45.0 then
        minScale, maxScale = 30.0, 88.0
    elseif isSoil or r.limitPct > 25.0 then
        minScale, maxScale = 10.0, 48.0
    end
    local valFrac = math.max(0.0, math.min(1.0, (r.primaryPct - minScale) / (maxScale - minScale)))
    local limFrac = math.max(0.0, math.min(1.0, (r.limitPct - minScale) / (maxScale - minScale)))

    drawRect(spec, padX, gaugeY, innerW, gaugeH, 1.0, 1.0, 1.0, 0.14)
    drawRect(spec, padX, gaugeY, innerW * valFrac, gaugeH, sr, sg, sb, 0.95)
    -- Crisp white Safe Limit marker tick
    drawRect(spec, padX + innerW * limFrac - 0.0011 * uiScale, gaugeY - 0.0025 * uiScale, 0.0022 * uiScale, gaugeH + 0.005 * uiScale, 1.0, 1.0, 1.0, 0.95)

    -- Structured key-value telemetry rows directly on the unified FS25 HUD glass (no dark inner box)
    local rowStep = 0.0212 * uiScale
    local rowStartY = gaugeY - 0.024 * uiScale

    local rowY = rowStartY
    local trSign = (r.trendPerHour >= 0) and "+" or ""
    local limitAndTrend = string.format("<= %.1f%%  (%s%.1f%%/h)", r.limitPct, trSign, r.trendPerHour)

    if isSoil then
        drawKeyValueRow(spec, padX, rightX, rowY, fsRow, getL10n("rhm_probe_lbl_location", "Location"), r.title, 1.0, 1.0, 1.0, false, innerW)
        rowY = rowY - rowStep
        drawKeyValueRow(spec, padX, rightX, rowY, fsRow, getL10n("rhm_probe_lbl_limit_trend", "Safe / Trend"), limitAndTrend, 0.94, 0.94, 0.94, true, innerW)
        rowY = rowY - rowStep
        local dragR, dragG, dragB = 1.0, 1.0, 1.0
        if r.dragPct > 15 then
            dragR, dragG, dragB = 0.95, 0.28, 0.02
        end
        drawKeyValueRow(spec, padX, rightX, rowY, fsRow, getL10n("rhm_probe_lbl_drag", "Root Share Drag"), string.format("+%.0f%%", r.dragPct), dragR, dragG, dragB, true, innerW)
        rowY = rowY - rowStep
        drawKeyValueRow(spec, padX, rightX, rowY, fsRow, getL10n("rhm_probe_lbl_micro", "Microclimate"), r.microText, 0.94, 0.94, 0.94, true, innerW)
        rowY = rowY - rowStep
        drawKeyValueRow(spec, padX, rightX, rowY, fsRow, getL10n("rhm_probe_lbl_window", "Drying Window"), r.forecastText, 0.06, 0.56, 0.88, true, innerW)
    else
        drawKeyValueRow(spec, padX, rightX, rowY, fsRow, getL10n("rhm_probe_lbl_crop", "Crop"), r.title, 1.0, 1.0, 1.0, false, innerW)
        rowY = rowY - rowStep
        drawKeyValueRow(spec, padX, rightX, rowY, fsRow, getL10n("rhm_probe_lbl_limit_trend", "Safe / Trend"), limitAndTrend, 0.94, 0.94, 0.94, true, innerW)
        rowY = rowY - rowStep
        drawKeyValueRow(spec, padX, rightX, rowY, fsRow, getL10n("rhm_probe_lbl_dew", "Straw / Dew"), r.strawText, 1.0, 1.0, 1.0, true, innerW)
        rowY = rowY - rowStep
        drawKeyValueRow(spec, padX, rightX, rowY, fsRow, getL10n("rhm_probe_lbl_micro", "Microclimate"), r.microText, 0.94, 0.94, 0.94, true, innerW)
        rowY = rowY - rowStep
        drawKeyValueRow(spec, padX, rightX, rowY, fsRow, getL10n("rhm_probe_lbl_window", "Drying Window"), r.forecastText, 0.06, 0.56, 0.88, true, innerW)
    end

    -- Bottom Recommendation Strip: clean neutral FS25 glass tint + crisp left severity accent bar
    local pillY = cardY + 0.028 * uiScale
    local pillH = 0.025 * uiScale
    drawRect(spec, padX, pillY, innerW, pillH, bgR, bgG, bgB, 0.42)
    drawRect(spec, padX, pillY, 0.0025 * uiScale, pillH, sr, sg, sb, 0.98)
    drawShadowedText(padX + 0.008 * uiScale, pillY + 0.007 * uiScale, fsSmall, r.adviceText, 0.98, 0.98, 0.98, 1.0, RenderText.ALIGN_LEFT, true)

    -- Compact footer: live aim target for next sample
    drawShadowedText(padX, cardY + 0.010 * uiScale, fsFoot, string.format("[LMB] %s: %s",
        getL10n("rhm_probe_lbl_aim", "Target"), spec.aimTargetText), 0.78, 0.79, 0.80, 0.98, RenderText.ALIGN_LEFT, false)

    resetTextState()
end
