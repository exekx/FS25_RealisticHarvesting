-- ============================================================================
-- RHM_HandToolMoistureMeter.lua
-- Realistic Harvesting Mod - FS25 HandTool Specialization for Dual Probes
-- ============================================================================
-- Supports two physical handheld instruments configured via XML:
--   mode="grain" : RHM ProGrain M1   (standing crop, combine, trailer)
--   mode="soil"  : RHM TerraProbe S1 (topsoil moisture, windrow/swath, bale, root digging drag)
-- Measurement feedback renders on the rigid 3D instrument LCD and via centered RHM popup.
-- ============================================================================

RHM_HandToolMoistureMeter = {}

local modName = g_currentModName
local modDirectory = g_currentModDirectory
local SPEC_NAME = "spec_" .. modName .. ".rhmMoistureProbe"

local RAYCAST_MASK = bit32.bor(
    CollisionFlag.VEHICLE or 0,
    CollisionFlag.DYNAMIC_OBJECT or 0,
    CollisionFlag.TERRAIN or 0,
    CollisionFlag.STATIC_OBJECT or 0,
    CollisionFlag.BUILDING or 0,
    CollisionFlag.DEFAULT or 0
)

local SOIL_TYPE_LABELS = {
    [1] = "rhm_probe_soiltype_loamy_sand",
    [2] = "rhm_probe_soiltype_sandy_loam",
    [3] = "rhm_probe_soiltype_loam",
    [4] = "rhm_probe_soiltype_silty_clay",
}

local MICRO_TAG_L10N = {
    lowland     = "rhm_probe_micro_hollow",
    hollow      = "rhm_probe_micro_hollow",
    hilltop     = "rhm_probe_micro_ridge",
    ridge       = "rhm_probe_micro_ridge",
    north_slope = "rhm_probe_micro_north",
    south_slope = "rhm_probe_micro_south",
    field_edge  = "rhm_probe_micro_edge",
    flat        = "rhm_probe_micro_open",
    open        = "rhm_probe_micro_open",
}

-- ----------------------------------------------------------------------------
-- HELPERS
-- ----------------------------------------------------------------------------

local function getL10n(key, fallback)
    if g_i18n ~= nil and g_i18n.hasText ~= nil and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback or key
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

local function isCutStubbleState(fruitDesc, growthState)
    if fruitDesc == nil or growthState == nil or growthState <= 0 then
        return true
    end
    if fruitDesc.cutStates ~= nil and fruitDesc.cutStates[growthState] == true then
        return true
    end
    if (fruitDesc.cutState or 0) > 0 and growthState == fruitDesc.cutState then
        return true
    end
    return false
end

local NON_CROP_GROUND_FILLTYPES = {
    LIME = true, STONE = true, MANURE = true, LIQUIDMANURE = true, DIGESTATE = true, SLURRY = true,
    FERTILIZER = true, LIQUIDFERTILIZER = true, HERBICIDE = true, SEEDS = true, SNOW = true,
    ROAD_SALT = true, SALT = true, WATER = true, MILK = true, DIESEL = true, DEF = true,
    METHANE = true, ELECTRICCHARGE = true, AIR = true, MINERAL_FEED = true, PIGFOOD = true,
    FORAGE = true, FORAGE_MIXING = true, TMR = true, SILAGE_ADDITIVE = true, WOOL = true,
    EGG = true, HONEY = true, WOODCHIPS = true, UNKNOWN = true, EMPTY = true,
}

local function isProbeableWindrowOrBaleFillType(cropName, isBale)
    if cropName == nil then
        return false
    end
    local upper = string.upper(tostring(cropName))
    if NON_CROP_GROUND_FILLTYPES[upper] then
        return false
    end
    if isBale then
        return true
    end
    return upper:find("STRAW", 1, true) ~= nil
        or upper:find("GRASS", 1, true) ~= nil
        or upper:find("DRYGRASS", 1, true) ~= nil
        or upper:find("HAY", 1, true) ~= nil
        or upper:find("SILAGE", 1, true) ~= nil
        or upper:find("CHAFF", 1, true) ~= nil
        or upper:find("ALFALFA", 1, true) ~= nil
        or upper:find("LUCERNE", 1, true) ~= nil
        or upper:find("CLOVER", 1, true) ~= nil
        or upper:find("VETCH", 1, true) ~= nil
        or upper:find("WINDROW", 1, true) ~= nil
        or upper:find("SWATH", 1, true) ~= nil
        or upper:find("_CUT", 1, true) ~= nil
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
    if forecast.status == "FROZEN" then
        if forecast.dryAtHour ~= nil then
            local safePrefix = getL10n("rhm_probe_fc_safe_at", "Optimal at"):gsub("[%s~]+$", "")
            return string.format("%s (~%s)", safePrefix, formatHourClock(forecast.dryAtHour))
        end
        return getL10n("rhm_probe_fc_frozen", "Frozen ground — wait for thaw")
    elseif forecast.status == "OVERDRY" then
        if forecast.dryAtHour ~= nil then
            local safePrefix = getL10n("rhm_probe_fc_safe_at", "Optimal at"):gsub("[%s~]+$", "")
            return string.format("%s (~%s)", safePrefix, formatHourClock(forecast.dryAtHour))
        end
        return getL10n("rhm_probe_fc_overdry", "Over-dry — wait for dew")
    elseif forecast.status == "RAINING" then
        if forecast.dryAtHour ~= nil then
            return string.format("%s (~%s)", getL10n("rhm_probe_fc_raining", "Raining"), formatHourClock(forecast.dryAtHour))
        end
        return getL10n("rhm_probe_fc_raining", "Raining")
    elseif forecast.status == "RAIN_SOON" and forecast.nextRainInHours ~= nil then
        return string.format("%s (%.1fh)", getL10n("rhm_probe_fc_rain_soon", "Rain soon"), forecast.nextRainInHours)
    elseif forecast.status == "OPTIMAL" then
        return getL10n("rhm_probe_fc_ready", "Ready to harvest")
    elseif forecast.dryAtHour ~= nil and forecast.hoursUntilDry ~= nil then
        local dryPrefix = getL10n("rhm_probe_fc_dry_at", "Safe at"):gsub("[%s~]+$", "")
        return string.format("%s ~%s (%.1fh)", dryPrefix, formatHourClock(forecast.dryAtHour), forecast.hoursUntilDry)
    elseif forecast.status == "WETTING" then
        return getL10n("rhm_probe_fc_wetting", "Moisture rising")
    end
    return getL10n("rhm_probe_fc_slow_dry", "Drying > 18h")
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
    SoundManager.registerSampleXMLPaths(xmlSchema, "handTool.rhmMoistureProbe.sounds", "invalid")
    xmlSchema:setXMLSpecializationType()
end

function RHM_HandToolMoistureMeter.registerFunctions(handToolType)
    SpecializationUtil.registerFunction(handToolType, "startProbeScan", RHM_HandToolMoistureMeter.startProbeScan)
    SpecializationUtil.registerFunction(handToolType, "resolveSamplePoint", RHM_HandToolMoistureMeter.resolveSamplePoint)
    SpecializationUtil.registerFunction(handToolType, "performProbeMeasurement", RHM_HandToolMoistureMeter.performProbeMeasurement)
    SpecializationUtil.registerFunction(handToolType, "sampleGrainTarget", RHM_HandToolMoistureMeter.sampleGrainTarget)
    SpecializationUtil.registerFunction(handToolType, "populateCropReading", RHM_HandToolMoistureMeter.populateCropReading)
    SpecializationUtil.registerFunction(handToolType, "sampleSoilTarget", RHM_HandToolMoistureMeter.sampleSoilTarget)
    SpecializationUtil.registerFunction(handToolType, "playProbeSound", RHM_HandToolMoistureMeter.playProbeSound)
    SpecializationUtil.registerFunction(handToolType, "updateLidPose", RHM_HandToolMoistureMeter.updateLidPose)
    SpecializationUtil.registerFunction(handToolType, "updateProbeLcd3D", RHM_HandToolMoistureMeter.updateProbeLcd3D)
end

function RHM_HandToolMoistureMeter.registerEventListeners(handToolType)
    SpecializationUtil.registerEventListener(handToolType, "onLoad", RHM_HandToolMoistureMeter)
    SpecializationUtil.registerEventListener(handToolType, "onDelete", RHM_HandToolMoistureMeter)
    SpecializationUtil.registerEventListener(handToolType, "onUpdate", RHM_HandToolMoistureMeter)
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
    spec.activateActionEventId = nil

    -- Resolve rigid 3D liquid-crystal mesh display child nodes (zero-allocation scenegraph visibility control, 0ms lag!)
    spec.lcd3d = {
        digits = { {}, {}, {} },
        dot = nil,
        pct = nil,
        bars = {},
        status = {},
        lastKey = "",
    }
    if spec.lcdNode ~= nil and entityExists(spec.lcdNode) and getNumOfChildren(spec.lcdNode) >= 7 then
        local l3 = spec.lcd3d
        for dIdx = 1, 3 do
            local dGrp = getChildAt(spec.lcdNode, dIdx - 1)
            if dGrp ~= nil and dGrp ~= 0 and getNumOfChildren(dGrp) >= 7 then
                for sIdx = 1, 7 do
                    l3.digits[dIdx][sIdx] = getChildAt(dGrp, sIdx - 1)
                end
            end
        end
        l3.dot = getChildAt(spec.lcdNode, 3)
        l3.pct = getChildAt(spec.lcdNode, 4)
        local bGrp = getChildAt(spec.lcdNode, 5)
        if bGrp ~= nil and bGrp ~= 0 then
            local nb = math.min(8, getNumOfChildren(bGrp))
            for i = 1, nb do
                l3.bars[i] = getChildAt(bGrp, i - 1)
            end
        end
        local sGrp = getChildAt(spec.lcdNode, 6)
        if sGrp ~= nil and sGrp ~= 0 then
            local ns = math.min(4, getNumOfChildren(sGrp))
            for i = 1, ns do
                l3.status[i] = getChildAt(sGrp, i - 1)
            end
        end
    end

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
        isContainer = false,
        isExternalSource = false,
        hasQuality = false,
        impurityPct = 0.0,
        crackedPct = 0.0,
        grainGrade = 0,
        qualityPriceMod = 0.0,
        qualityMachineType = "grain",
    }

    -- Load dedicated 2D probe audio samples
    spec.samples = {}

    if self.isClient then
        local baseDir = self.baseDirectory or modDirectory
        if g_soundManager ~= nil and g_soundManager.loadSample2DFromXML ~= nil then
            spec.samples.scan = g_soundManager:loadSample2DFromXML(xmlFile, "handTool.rhmMoistureProbe.sounds", "scan", baseDir, 1, AudioGroup.VEHICLE)
            spec.samples.complete = g_soundManager:loadSample2DFromXML(xmlFile, "handTool.rhmMoistureProbe.sounds", "complete", baseDir, 1, AudioGroup.VEHICLE)
            spec.samples.invalid = g_soundManager:loadSample2DFromXML(xmlFile, "handTool.rhmMoistureProbe.sounds", "invalid", baseDir, 1, AudioGroup.VEHICLE)
        end
    end

    if self.isClient then
        self:updateProbeLcd3D(spec)
    end
end

function RHM_HandToolMoistureMeter:onDelete()
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    if g_soundManager ~= nil and spec.samples ~= nil then
        g_soundManager:deleteSamples(spec.samples)
        spec.samples = nil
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
    self:updateLidPose(spec, 0.0) -- start cleanly open showing steel grinding chamber
    self:updateProbeLcd3D(spec)

    local nm = g_realisticHarvestManager and g_realisticHarvestManager.notificationManager
    if nm ~= nil and nm.triggerEventTutorial ~= nil then
        nm:triggerEventTutorial(
            "HANDHELD_PROBE",
            "rhm_tut_probe_title", "MOISTURE & QUALITY PROBE",
            "rhm_tut_probe_msg",
            "Hold Left Mouse Button to scan standing crops, combine hoppers, trailers, silos, soil, or windrows. The grain meter also reads Quality Class, Trash %, and Cracked % in storage.",
            0
        )
    end
end

function RHM_HandToolMoistureMeter:onHeldEnd()
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    spec.isHeldLocal = false
    spec.isScanning = false
    spec.scanElapsedMs = 0
    spec.lidReopenState = 0
    spec.lidReopenElapsedMs = 0

    if g_soundManager ~= nil and spec.samples ~= nil then
        if spec.samples.scan ~= nil then
            g_soundManager:stopSample(spec.samples.scan)
        end
        if spec.samples.complete ~= nil then
            g_soundManager:stopSample(spec.samples.complete)
        end
        if spec.samples.invalid ~= nil then
            g_soundManager:stopSample(spec.samples.invalid)
        end
    end

    if self.graphicalNode ~= nil and entityExists(self.graphicalNode) then
        setTranslation(self.graphicalNode, spec.origPosX, spec.origPosY, spec.origPosZ)
        setRotation(self.graphicalNode, spec.origRotX, spec.origRotY, spec.origRotZ)
    end
    if self.isClient then
        self:updateLidPose(spec, 1.0) -- seat lid neatly closed when stowed away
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

function RHM_HandToolMoistureMeter:playProbeSound(soundType)
    if not self.isClient then return end
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    local kind = soundType
    if kind == true then
        kind = "complete"
    elseif kind == false or kind == nil then
        kind = "scan"
    end

    if g_soundManager ~= nil and spec.samples ~= nil then
        if spec.samples.scan ~= nil then
            if kind == "scan" then
                g_soundManager:stopSample(spec.samples.scan)
            else
                g_soundManager:stopSample(spec.samples.scan, 0, 0.05)
            end
        end
        if spec.samples.complete ~= nil then
            g_soundManager:stopSample(spec.samples.complete)
        end
        if spec.samples.invalid ~= nil then
            g_soundManager:stopSample(spec.samples.invalid)
        end

        local sample = spec.samples[kind]
        if sample == nil and kind == "invalid" then
            sample = spec.samples.complete
        end
        if sample ~= nil then
            g_soundManager:playSample(sample)
            return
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
    local notifMgr = RHM_NotificationManager and RHM_NotificationManager.INSTANCE
    if notifMgr ~= nil and notifMgr.dismissProbeReport ~= nil then
        notifMgr:dismissProbeReport()
    end
    spec.isScanning = true
    spec.scanElapsedMs = 0
    spec.lidReopenState = 0
    spec.lidReopenElapsedMs = 0
    self:playProbeSound("scan")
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

    if spec.isScanning then
        spec.scanElapsedMs = spec.scanElapsedMs + dt
        local progress = math.min(1.0, spec.scanElapsedMs / spec.scanDurationMs)

        if self.graphicalNode ~= nil and entityExists(self.graphicalNode) then
            local wave = math.sin(progress * math.pi)
            if spec.mode == "soil" then
                setTranslation(self.graphicalNode, spec.origPosX, spec.origPosY - 0.058 * wave, spec.origPosZ - 0.020 * wave)
                setRotation(self.graphicalNode, spec.origRotX + 0.10 * wave, spec.origRotY, spec.origRotZ)
            else
                -- Subtle grinding torque vibration while screwing the lid down (22%..90%)
                local grindEnv = (progress > 0.22 and progress < 0.90) and math.sin(((progress - 0.22) / 0.68) * math.pi) or 0.0
                local vib = math.sin(progress * math.pi * 10.0) * 0.0032 * grindEnv
                setTranslation(self.graphicalNode, spec.origPosX + vib, spec.origPosY + 0.008 * wave, spec.origPosZ)
                setRotation(self.graphicalNode, spec.origRotX - 0.04 * wave, spec.origRotY, spec.origRotZ + vib * 4.0)
            end
        end

        -- Drive 3D LCD scanning chase + progress bars cleanly via scenegraph
        self:updateProbeLcd3D(spec)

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
            self:playProbeSound(spec.reading.valid and "complete" or "invalid")
            local notifMgr = RHM_NotificationManager and RHM_NotificationManager.INSTANCE
            if notifMgr ~= nil and notifMgr.showProbeReport ~= nil then
                local durMs = (spec.reading.isPersistent == true) and 0 or (spec.reading.valid and 8000 or 4500)
                notifMgr:showProbeReport(spec.reading, durMs)
            end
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

function RHM_HandToolMoistureMeter:performProbeMeasurement()
    local spec = self[SPEC_NAME]
    if spec == nil then return end

    local isMoistureEnabled = not (g_realisticHarvestManager ~= nil
        and g_realisticHarvestManager.settings ~= nil
        and g_realisticHarvestManager.settings.enableMoisture == false)
    if not isMoistureEnabled then
        local r = spec.reading
        r.mode = spec.mode
        r.instrumentMode = spec.mode
        r.valid = false
        r.isContainer = false
        r.isExternalSource = false
        r.hasQuality = false
        r.impurityPct = 0.0
        r.crackedPct = 0.0
        r.grainGrade = 0
        r.qualityPriceMod = 0.0
        r.qualityMachineType = "grain"
        r.fieldId = 0
        r.title = getL10n("rhm_probe_disabled_title", "Moisture system disabled")
        r.sourceTag = "--"
        r.statusBadge = getL10n("rhm_probe_disabled_badge", "OFF")
        r.primaryPct = 0.0
        r.limitPct = 0.0
        r.strawPct = 0.0
        r.trendPerHour = 0.0
        r.microText = "--"
        r.forecastText = getL10n("rhm_probe_disabled_hint", "Enable Moisture Simulation in Game Settings")
        r.adviceText = ""
        r.severity = 1
        spec.hasReading = true
        spec.lastReadTimeMs = g_time or 0
        self:updateProbeLcd3D(spec)
        return
    end

    local player = self:getCarryingPlayer()
    if player == nil then return end

    local tx, ty, tz, hitObjId = self:resolveSamplePoint(player, spec)

    local mSys = (g_realisticHarvestManager ~= nil and g_realisticHarvestManager.moistureSystem ~= nil)
        and g_realisticHarvestManager.moistureSystem
        or nil

    if spec.mode == "soil" then
        self:sampleSoilTarget(spec, mSys, tx, ty, tz, hitObjId)
    else
        self:sampleGrainTarget(spec, mSys, tx, ty, tz, hitObjId)
    end

    spec.hasReading = true
    spec.lastReadTimeMs = g_time or 0
    self:updateProbeLcd3D(spec)
end

local SILO_EXCLUDED_FILLS = {
    DIESEL = true, DEF = true, AIR = true, ELECTRICCHARGE = true,
    STRAW = true, GRASS = true, GRASS_WINDROW = true, DRYGRASS = true, DRYGRASS_WINDROW = true,
    HAY = true, SILAGE = true, CHAFF = true, MANURE = true, LIQUIDMANURE = true, DIGESTATE = true,
    LIME = true, FERTILIZER = true, LIQUIDFERTILIZER = true, HERBICIDE = true, SEEDS = true,
    WATER = true, MILK = true, WOODCHIPS = true, FORAGE = true, FORAGE_MIXING = true,
    MINERAL_FEED = true, PIGFOOD = true, ROAD_SALT = true, SNOW = true, STONE = true,
}

local function formatSiloVolume(liters)
    local rounded = math.floor((tonumber(liters) or 0) + 0.5)
    if g_i18n ~= nil and g_i18n.formatVolume ~= nil then
        return g_i18n:formatVolume(rounded, 0)
    end
    return string.format("%d L", rounded)
end

local function resolveHitObject(hitObjId)
    if hitObjId == nil or hitObjId == 0 or g_currentMission == nil or g_currentMission.getNodeObject == nil then
        return nil
    end
    local node = hitObjId
    for _ = 1, 8 do
        local obj = g_currentMission:getNodeObject(node)
        if obj ~= nil then
            return obj
        end
        if getParent == nil or entityExists == nil or not entityExists(node) then
            break
        end
        node = getParent(node)
        if node == nil or node == 0 then
            break
        end
    end
    return nil
end

local function findActiveInfoTriggerSilo()
    local placeables = g_currentMission and g_currentMission.placeableSystem and g_currentMission.placeableSystem.placeables
    if placeables == nil then
        return nil
    end
    for _, p in ipairs(placeables) do
        if p ~= nil and p.spec_infoTrigger ~= nil and p.spec_infoTrigger.showInfo == true
            and (p.spec_silo ~= nil or p.spec_siloExtension ~= nil) then
            return p
        end
    end
    return nil
end

local function collectPlaceableStorages(placeable)
    local storages = {}
    local seen = {}
    local function addStorage(st)
        if st ~= nil and not seen[st] then
            seen[st] = true
            table.insert(storages, st)
        end
    end
    if placeable.spec_silo ~= nil then
        if placeable.spec_silo.storages ~= nil then
            for _, st in ipairs(placeable.spec_silo.storages) do
                addStorage(st)
            end
        end
        if placeable.spec_silo.loadingStation ~= nil and placeable.spec_silo.loadingStation.sourceStorages ~= nil then
            for _, st in pairs(placeable.spec_silo.loadingStation.sourceStorages) do
                addStorage(st)
            end
        end
    end
    if placeable.spec_siloExtension ~= nil and placeable.spec_siloExtension.storage ~= nil then
        addStorage(placeable.spec_siloExtension.storage)
    end
    return storages
end

local function cloneReadingShallow(src)
    local copy = {}
    for k, v in pairs(src) do
        if k ~= "siloPages" then
            copy[k] = v
        end
    end
    return copy
end

function RHM_HandToolMoistureMeter:sampleGrainTarget(spec, mSys, tx, ty, tz, hitObjId)
    local r = spec.reading
    r.mode = "grain"
    r.instrumentMode = "grain"
    r.valid = false
    r.isContainer = false
    r.isPersistent = false
    r.siloPages = nil
    r.siloPageIdx = 1
    r.isExternalSource = false
    r.hasQuality = false
    r.impurityPct = 0.0
    r.crackedPct = 0.0
    r.grainGrade = 0
    r.qualityPriceMod = 0.0
    r.qualityMachineType = "grain"
    r.fieldId = (g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil)
        and (g_farmlandManager:getFarmlandIdAtWorldPosition(tx, tz) or 0) or 0

    local cropName = nil
    local cropTitle = nil
    local cropFillTypeIdx = nil
    local matchedFuIdx = 1
    local matchedBatch = nil
    local matchedCombineSpec = nil
    local fieldPrefixUpper = string.upper(getL10n("rhm_probe_field_prefix", "Field"))
    local sourceTag = fieldPrefixUpper
    local isContainer = false
    local overrideMoisture = nil
    local usedExtObj = false
    local isExtSync = (RHM_MoistureAdapter ~= nil and RHM_MoistureAdapter.isUsingExternalProvider ~= nil and RHM_MoistureAdapter.isUsingExternalProvider() == true)
    local qMgr = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager

    -- 1) Vehicle / Combine / Trailer
    if hitObjId ~= nil and hitObjId ~= 0 and g_currentMission ~= nil and g_currentMission.getNodeObject ~= nil then
        local obj = resolveHitObject(hitObjId)
        if obj == nil and (g_currentMission == nil or hitObjId ~= g_currentMission.terrainRootNode) then
            obj = findActiveInfoTriggerSilo()
        end
        if obj ~= nil and obj.spec_fillUnit ~= nil and obj.getFillUnits ~= nil then
            isContainer = true
            local isCombineObj = (obj.spec_rhm_Combine ~= nil)
            sourceTag = isCombineObj
                and string.upper(getL10n("rhm_probe_src_combine", "COMBINE"))
                or string.upper(getL10n("rhm_probe_src_trailer", "TRAILER"))

            local fillUnits = obj:getFillUnits()
            if fillUnits ~= nil then
                for i = 1, #fillUnits do
                    local fu = fillUnits[i]
                    if fu ~= nil and fu.fillLevel ~= nil and fu.fillLevel > 1.0 and fu.fillType ~= nil and fu.fillType ~= FillType.UNKNOWN then
                        local fn, ft = resolveCropFillInfo(fu.fillType)
                        if fn ~= nil and fn ~= "DIESEL" and fn ~= "DEF" and fn ~= "AIR" and fn ~= "ELECTRICCHARGE" then
                            cropName = fn
                            cropTitle = ft
                            cropFillTypeIdx = fu.fillType
                            matchedFuIdx = i
                            if isCombineObj then
                                local cSpec = obj.spec_rhm_Combine
                                matchedCombineSpec = cSpec
                                if isExtSync and RHM_MoistureAdapter ~= nil and RHM_MoistureAdapter.getObjectMoisture ~= nil then
                                    local extObj = RHM_MoistureAdapter.getObjectMoisture(obj, fu.fillType, i)
                                    if extObj ~= nil and extObj > 0 then
                                        overrideMoisture = extObj
                                        usedExtObj = true
                                    end
                                end
                                if overrideMoisture == nil then
                                    if cSpec.tankMoisturePct ~= nil and cSpec.tankMoisturePct > 0 then
                                        overrideMoisture = cSpec.tankMoisturePct
                                    elseif cSpec.data ~= nil and cSpec.data.moisture ~= nil and cSpec.data.moisture > 0 then
                                        overrideMoisture = cSpec.data.moisture
                                    end
                                end
                            else
                                if qMgr ~= nil and qMgr.getVehicleBatchForObject ~= nil then
                                    matchedBatch = qMgr:getVehicleBatchForObject(obj, i)
                                    if matchedBatch == nil and qMgr.getFirstVehicleBatchForObject ~= nil then
                                        matchedBatch = qMgr:getFirstVehicleBatchForObject(obj)
                                    end
                                elseif qMgr ~= nil and obj.uniqueId ~= nil then
                                    matchedBatch = qMgr:getVehicleBatch(obj.uniqueId, i)
                                    if matchedBatch == nil then
                                        matchedBatch = qMgr:getFirstVehicleBatch(obj.uniqueId)
                                    end
                                end
                                if isExtSync and RHM_MoistureAdapter ~= nil and RHM_MoistureAdapter.getObjectMoisture ~= nil then
                                    local extObj = RHM_MoistureAdapter.getObjectMoisture(obj, fu.fillType, i)
                                    if extObj ~= nil and extObj > 0 then
                                        overrideMoisture = extObj
                                        usedExtObj = true
                                    end
                                end
                                if overrideMoisture == nil and matchedBatch ~= nil and (matchedBatch.moisture or 0) > 0.1 then
                                    overrideMoisture = matchedBatch.moisture
                                end
                                if overrideMoisture == nil and mSys ~= nil then
                                    local storedM = nil
                                    if mSys.getContainerMoistureForVehicle ~= nil then
                                        storedM = mSys:getContainerMoistureForVehicle(obj)
                                    elseif mSys.getContainerMoisture ~= nil and obj.uniqueId ~= nil then
                                        storedM = mSys:getContainerMoisture(obj.uniqueId)
                                    end
                                    if storedM ~= nil and storedM > 0 then
                                        overrideMoisture = storedM
                                    end
                                end
                                if overrideMoisture == nil and obj.rhmStoredMoisturePct ~= nil and obj.rhmStoredMoisturePct > 0 then
                                    overrideMoisture = obj.rhmStoredMoisturePct
                                end
                            end
                            break
                        end
                    end
                end
            end

            if cropName == nil then
                if not isCombineObj then
                    obj.rhmStoredMoisturePct = nil
                    if mSys ~= nil then
                        if mSys.clearContainerMoistureForVehicle ~= nil then
                            mSys:clearContainerMoistureForVehicle(obj, g_server ~= nil)
                        elseif mSys.setContainerMoisture ~= nil and obj.uniqueId ~= nil then
                            mSys:setContainerMoisture(obj.uniqueId, nil, nil, g_server ~= nil, obj)
                        end
                    end
                end
                r.valid = false
                r.isContainer = true
                r.title = getL10n("rhm_probe_empty_container", "Container is empty")
                r.sourceTag = sourceTag
                r.statusBadge = "--"
                r.primaryPct = 0.0
                r.limitPct = 14.5
                r.strawPct = 0.0
                r.trendPerHour = 0.0
                r.microText = "--"
                r.forecastText = getL10n("rhm_probe_empty_hint", "No harvested grain inside to sample")
                r.adviceText = ""
                r.severity = 1
                return
            end

            if not isCombineObj and overrideMoisture == nil then
                local resolvedMType = (cropFillTypeIdx ~= nil and RHM_GrainQualityManager and RHM_GrainQualityManager.resolveQualityMachineType)
                    and RHM_GrainQualityManager.resolveQualityMachineType(cropFillTypeIdx) or nil
                if resolvedMType == "root" then
                    r.valid = false
                    r.isContainer = true
                    r.title = cropTitle or cropName
                    r.sourceTag = sourceTag
                    r.statusBadge = "--"
                    r.primaryPct = 0.0
                    r.limitPct = 14.5
                    r.strawPct = 0.0
                    r.trendPerHour = 0.0
                    r.microText = "--"
                    r.forecastText = getL10n("rhm_probe_err_use_soil_probe", "Root crop: use TerraProbe S1")
                    r.adviceText = ""
                    r.severity = 1
                    return
                elseif matchedBatch ~= nil then
                    if matchedBatch.moisture ~= nil and matchedBatch.moisture > 0.1 then
                        overrideMoisture = matchedBatch.moisture
                    else
                        overrideMoisture = nil
                    end
                else
                    r.valid = false
                    r.isContainer = true
                    r.title = cropTitle or cropName
                    r.sourceTag = sourceTag
                    r.statusBadge = "--"
                    r.primaryPct = 0.0
                    r.limitPct = 14.5
                    r.strawPct = 0.0
                    r.trendPerHour = 0.0
                    r.microText = "--"
                    r.forecastText = getL10n("rhm_probe_no_stored_data", "No moisture record for this load")
                    r.adviceText = ""
                    r.severity = 1
                    return
                end
            end
        elseif obj ~= nil then
            local placeable = (obj.spec_silo ~= nil or obj.spec_siloExtension ~= nil) and obj or obj.placeable
            if placeable ~= nil and (placeable.spec_silo ~= nil or placeable.spec_siloExtension ~= nil) then
                isContainer = true
                local siloLabel = (placeable.getName and placeable:getName())
                    or (g_i18n and g_i18n:hasText("category_silos") and g_i18n:getText("category_silos"))
                    or "SILO"
                sourceTag = string.upper(tostring(siloLabel))

                local storages = collectPlaceableStorages(placeable)
                local byFt = {}
                for _, st in ipairs(storages) do
                    local levels = (st.getFillLevels ~= nil and st:getFillLevels()) or st.fillLevels
                    if levels ~= nil then
                        for ftIdx, lvl in pairs(levels) do
                            if lvl ~= nil and lvl > 1.0 and ftIdx ~= nil and ftIdx ~= FillType.UNKNOWN then
                                local fn, ft = resolveCropFillInfo(ftIdx)
                                if fn ~= nil and not SILO_EXCLUDED_FILLS[string.upper(fn)] then
                                    local b = nil
                                    if qMgr ~= nil then
                                        if qMgr.getStorageBatchForObject ~= nil then
                                            b = qMgr:getStorageBatchForObject(st, ftIdx)
                                        elseif qMgr.getStorageBatch ~= nil then
                                            local sKey = qMgr:resolveStorageKey(st)
                                            if sKey ~= nil then
                                                b = qMgr:getStorageBatch(sKey, ftIdx)
                                            end
                                        end
                                    end
                                    local rec = byFt[ftIdx]
                                    if rec == nil then
                                        rec = {
                                            ftIdx = ftIdx,
                                            cropName = fn,
                                            cropTitle = ft or fn,
                                            totalLiters = 0.0,
                                            batch = nil,
                                            mType = (RHM_GrainQualityManager and RHM_GrainQualityManager.resolveQualityMachineType)
                                                and RHM_GrainQualityManager.resolveQualityMachineType(ftIdx) or "grain",
                                        }
                                        byFt[ftIdx] = rec
                                    end
                                    rec.totalLiters = rec.totalLiters + lvl
                                    if rec.batch == nil and b ~= nil then
                                        rec.batch = b
                                    end
                                end
                            end
                        end
                    end
                end

                local grainCandidates = {}
                local rootCandidates = {}
                for _, rec in pairs(byFt) do
                    if rec.mType == "root" then
                        table.insert(rootCandidates, rec)
                    else
                        table.insert(grainCandidates, rec)
                    end
                end

                if #grainCandidates == 0 then
                    if #rootCandidates > 0 then
                        table.sort(rootCandidates, function(a, b)
                            if a.totalLiters ~= b.totalLiters then return a.totalLiters > b.totalLiters end
                            return a.ftIdx < b.ftIdx
                        end)
                        local c0 = rootCandidates[1]
                        r.valid = false
                        r.isContainer = true
                        r.isPersistent = true
                        r.title = string.format("%s (%s)", c0.cropTitle, formatSiloVolume(c0.totalLiters))
                        r.sourceTag = sourceTag
                        r.statusBadge = "--"
                        r.primaryPct = 0.0
                        r.limitPct = 22.0
                        r.strawPct = 0.0
                        r.trendPerHour = 0.0
                        r.microText = "--"
                        r.forecastText = getL10n("rhm_probe_err_use_soil_probe", "Root crop: use TerraProbe S1")
                        r.adviceText = ""
                        r.severity = 1
                        return
                    end
                    r.valid = false
                    r.isContainer = true
                    r.isPersistent = false
                    r.title = getL10n("rhm_probe_empty_container", "Container is empty")
                    r.sourceTag = sourceTag
                    r.statusBadge = "--"
                    r.primaryPct = 0.0
                    r.limitPct = 14.5
                    r.strawPct = 0.0
                    r.trendPerHour = 0.0
                    r.microText = "--"
                    r.forecastText = getL10n("rhm_probe_empty_hint", "No harvested grain inside to sample")
                    r.adviceText = ""
                    r.severity = 1
                    return
                end

                table.sort(grainCandidates, function(a, b)
                    if a.totalLiters ~= b.totalLiters then return a.totalLiters > b.totalLiters end
                    return a.ftIdx < b.ftIdx
                end)

                local pages = {}
                local hasExtMoist = (RHM_MoistureAdapter ~= nil
                    and RHM_MoistureAdapter.hasExternalPricingProvider ~= nil
                    and RHM_MoistureAdapter.hasExternalPricingProvider())
                for _, c in ipairs(grainCandidates) do
                    local dispTitle = string.format("%s (%s)", c.cropTitle, formatSiloVolume(c.totalLiters))
                    r.hasQuality = false
                    r.impurityPct = 0.0
                    r.crackedPct = 0.0
                    r.grainGrade = 0
                    r.qualityPriceMod = 0.0
                    r.qualityMachineType = c.mType or "grain"
                    local extSiloM = nil
                    if isExtSync and RHM_MoistureAdapter ~= nil and RHM_MoistureAdapter.getObjectMoisture ~= nil then
                        local extObj = RHM_MoistureAdapter.getObjectMoisture(placeable, c.ftIdx, nil)
                        if extObj ~= nil and extObj > 0 then
                            extSiloM = extObj
                        end
                    end
                    if c.batch ~= nil or extSiloM ~= nil then
                        local ovM = extSiloM
                            or ((c.batch ~= nil and c.batch.moisture ~= nil and c.batch.moisture > 0.1)
                                and c.batch.moisture or nil)
                        self:populateCropReading(
                            spec, mSys, tx, tz, c.cropName, dispTitle, c.ftIdx,
                            sourceTag, false, true, ovM, (extSiloM ~= nil), false
                        )
                        if r.valid == true and c.batch ~= nil and qMgr ~= nil and qMgr:getQualityMode() > 1 then
                            local qMType = c.batch.machineType or c.mType
                            if qMType ~= nil then
                                local imp = c.batch.impurity or 0.0
                                local crk = c.batch.cracked or 0.0
                                local grade, priceMod = RHM_CombineMemory.computeCropQualityGrade(imp, crk, r.primaryPct, r.limitPct, hasExtMoist)
                                r.hasQuality = true
                                r.impurityPct = imp
                                r.crackedPct = crk
                                r.grainGrade = grade
                                r.qualityPriceMod = priceMod
                                r.qualityMachineType = qMType
                            end
                        end
                    else
                        r.valid = false
                        r.isContainer = true
                        r.title = dispTitle
                        r.sourceTag = sourceTag
                        r.statusBadge = "--"
                        r.primaryPct = 0.0
                        r.limitPct = 14.5
                        r.strawPct = 0.0
                        r.trendPerHour = 0.0
                        r.microText = "--"
                        r.forecastText = getL10n("rhm_probe_no_stored_data", "No moisture record for this load")
                        r.adviceText = ""
                        r.severity = 1
                    end
                    table.insert(pages, cloneReadingShallow(r))
                end

                local firstPage = pages[1]
                for k, v in pairs(firstPage) do
                    r[k] = v
                end
                r.isPersistent = true
                r.siloPages = pages
                r.siloPageIdx = 1
                return
            end
        end
    end

    -- 2) Standing crop at world pos ONLY (strictly ignore harvested stubble / cutState)
    if cropName == nil and FSDensityMapUtil ~= nil and FSDensityMapUtil.getFruitTypeIndexAtWorldPos ~= nil then
        local fruitIdx, growthState = FSDensityMapUtil.getFruitTypeIndexAtWorldPos(tx, tz)
        if fruitIdx ~= nil and fruitIdx ~= FruitType.UNKNOWN and g_fruitTypeManager ~= nil then
            local fruitDesc = g_fruitTypeManager:getFruitTypeByIndex(fruitIdx)
            if fruitDesc ~= nil and not isCutStubbleState(fruitDesc, growthState) then
                cropName = (fruitDesc.name ~= nil and fruitDesc.name ~= "") and fruitDesc.name
                    or (fruitDesc.fillType ~= nil and fruitDesc.fillType.name) or nil
                cropTitle = (fruitDesc.title ~= nil and fruitDesc.title ~= "") and fruitDesc.title
                    or (fruitDesc.fillType ~= nil and (fruitDesc.fillType.title or fruitDesc.fillType.name))
                    or cropName
                if fruitDesc.fillType ~= nil then
                    cropFillTypeIdx = fruitDesc.fillType.index
                end
                if cropName ~= nil then
                    sourceTag = (r.fieldId > 0) and string.format("%s #%d", fieldPrefixUpper, r.fieldId) or fieldPrefixUpper
                end
            end
        end
    end

    if cropName == nil then
        r.valid = false
        r.isContainer = false
        r.title = getL10n("rhm_probe_no_crop", "No crop detected")
        r.sourceTag = "--"
        r.statusBadge = "--"
        r.primaryPct = 0.0
        r.limitPct = 14.5
        r.strawPct = 0.0
        r.trendPerHour = 0.0
        r.microText = "--"
        r.forecastText = getL10n("rhm_probe_aim_crop", "Aim at standing crop, combine, or trailer")
        r.adviceText = ""
        r.severity = 0
        return
    end

    self:populateCropReading(
        spec, mSys, tx, tz, cropName, cropTitle, cropFillTypeIdx,
        sourceTag, false, isContainer, overrideMoisture,
        (isContainer and usedExtObj) or ((not isContainer) and isExtSync), false
    )

    -- Populate container crop quality metrics (Grain / Specialty) when tracking is enabled
    if r.valid == true and isContainer and qMgr ~= nil and qMgr:getQualityMode() > 1 then
        local qMType = RHM_GrainQualityManager.resolveQualityMachineType(cropFillTypeIdx)
        if qMType ~= nil then
            local imp, crk = nil, nil
            if matchedCombineSpec ~= nil and (matchedCombineSpec.data == nil or matchedCombineSpec.data.hasQualitySupport ~= false) then
                imp = (matchedCombineSpec.tankImpurityPct ~= nil and matchedCombineSpec.tankImpurityPct)
                    or (matchedCombineSpec.data and matchedCombineSpec.data.impurityPct) or nil
                crk = (matchedCombineSpec.tankCrackedPct ~= nil and matchedCombineSpec.tankCrackedPct)
                    or (matchedCombineSpec.data and matchedCombineSpec.data.crackedPct) or nil
            elseif matchedBatch ~= nil then
                imp = matchedBatch.impurity or 0.0
                crk = matchedBatch.cracked or 0.0
                qMType = matchedBatch.machineType or qMType
            end
            if imp ~= nil and crk ~= nil then
                local hasExtMoist = (RHM_MoistureAdapter ~= nil
                    and RHM_MoistureAdapter.hasExternalPricingProvider ~= nil
                    and RHM_MoistureAdapter.hasExternalPricingProvider())
                local grade, priceMod = RHM_CombineMemory.computeCropQualityGrade(imp, crk, r.primaryPct, r.limitPct, hasExtMoist)
                r.hasQuality = true
                r.impurityPct = imp
                r.crackedPct = crk
                r.grainGrade = grade
                r.qualityPriceMod = priceMod
                r.qualityMachineType = qMType
            end
        end
    end
end

function RHM_HandToolMoistureMeter:populateCropReading(
    spec, mSys, tx, tz, cropName, cropTitle, cropFillTypeIdx,
    sourceTag, isPickup, isContainer, overrideMoisture, isExtSync, allowSoilFallback
)
    local r = spec.reading
    if cropTitle == nil and g_fillTypeManager ~= nil then
        local ft = g_fillTypeManager:getFillTypeByName(cropName)
        cropTitle = (ft ~= nil and ft.title) or cropName
    end

    local machineType = resolveMachineTypeForCrop(cropName, mSys, isPickup)
    local sample = nil
    local forecast = nil

    if RHM_MoistureAdapter ~= nil and RHM_MoistureAdapter.samplePositionInto ~= nil then
        sample = RHM_MoistureAdapter.samplePositionInto(spec._sample, tx, tz, cropName, machineType, isPickup, cropFillTypeIdx)
    elseif mSys ~= nil then
        sample = mSys:sampleInto(spec._sample, tx, tz, cropName, machineType, isPickup)
    end

    local mMode = sample and sample.moistureMode or RHM_MoistureSystem.MODE_GRAIN
    local isSoilCrop = (mMode == RHM_MoistureSystem.MODE_SOIL)

    -- Subterranean root crops cannot be measured in a grain cup:
    -- ProGrain M1 directs to Soil Probe; TerraProbe S1 falls through cleanly to soil sampling.
    if isSoilCrop then
        if allowSoilFallback then
            return false
        end
        r.mode = "grain"
        r.instrumentMode = spec.mode
        r.valid = false
        r.isContainer = isContainer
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
        return true
    end

    local validOverride = (type(overrideMoisture) == "number" and overrideMoisture > 0.1)
    local primaryPct = (validOverride and overrideMoisture) or (sample and sample.primaryMoisturePct) or 13.5
    local limitPct = (sample and sample.moistureLimitPct) or 14.5
    local minDryPct = (sample and sample.moistureMinDryPct) or 0.0
    local strawPct = (sample and sample.strawWetnessPct) or 0.0
    local strawRatio = (sample and sample.strawWetnessRatio) or 0.0
    local usedExternal = (sample ~= nil and sample.source == "external") or (isExtSync and validOverride)

    if not isContainer and mSys ~= nil then
        forecast = mSys:getHarvestWindowForecast(tx, tz, cropName, machineType, isPickup, primaryPct, limitPct)
    end

    r.mode = "grain"
    r.instrumentMode = spec.mode
    r.valid = true
    r.isContainer = isContainer
    r.isExternalSource = usedExternal
    r.title = cropTitle or cropName
    r.sourceTag = usedExternal and (sourceTag .. " | EXT") or sourceTag
    r.primaryPct = primaryPct
    r.limitPct = limitPct
    r.minDryPct = minDryPct
    r.soilFrost = (sample and sample.soilFrost) or 0.0
    if isContainer and spec.mode == "soil" then
        r.primaryLabel = getL10n("rhm_probe_unit_bale", "BALE MOISTURE")
    elseif mMode == RHM_MoistureSystem.MODE_WINDROW then
        r.primaryLabel = getL10n("rhm_probe_unit_windrow", "WINDROW MOISTURE")
    elseif mMode == RHM_MoistureSystem.MODE_FORAGE then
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
    r.forecastText = isContainer and "--" or formatForecastString(forecast)

    local excess = primaryPct - limitPct
    if excess > 4.0 then
        r.adviceText = getL10n("rhm_probe_adv_wait", "Too wet - wait for drying window")
        r.statusBadge = getL10n("rhm_probe_badge_too_wet", "TOO WET")
        r.severity = 3
    elseif excess > 0.5 then
        r.adviceText = getL10n("rhm_probe_adv_tune", "Damp - tune Green Zone / slow down")
        r.statusBadge = getL10n("rhm_probe_badge_damp", "DAMP")
        r.severity = 2
    elseif minDryPct > 0.0 and primaryPct < minDryPct then
        r.adviceText = getL10n("rhm_probe_adv_overdry", "Over-dry! Shatter & cracking risk — lower rotor/fan or harvest with dew")
        r.statusBadge = getL10n("rhm_probe_badge_overdry", "OVER-DRY")
        r.severity = (primaryPct < (minDryPct - 1.5)) and 2 or 1
    elseif (not isContainer) and strawRatio > 0.55 then
        r.adviceText = getL10n("rhm_probe_adv_dew", "Heavy dew on straw - avoid chopping")
        r.statusBadge = getL10n("rhm_probe_badge_heavy_dew", "HEAVY DEW")
        r.severity = 1
    else
        r.adviceText = getL10n("rhm_probe_adv_optimal", "Optimal harvest moisture")
        r.statusBadge = getL10n("rhm_probe_badge_optimal", "OPTIMAL")
        r.severity = 0
    end
    return true
end

function RHM_HandToolMoistureMeter:sampleSoilTarget(spec, mSys, tx, ty, tz, hitObjId)
    local r = spec.reading
    r.instrumentMode = "soil"
    r.isPersistent = false
    r.siloPages = nil
    r.siloPageIdx = 1
    r.hasQuality = false
    r.impurityPct = 0.0
    r.crackedPct = 0.0
    r.grainGrade = 0
    r.qualityPriceMod = 0.0
    r.qualityMachineType = "root"
    r.fieldId = (g_farmlandManager ~= nil and g_farmlandManager.getFarmlandIdAtWorldPosition ~= nil)
        and (g_farmlandManager:getFarmlandIdAtWorldPosition(tx, tz) or 0) or 0

    local isExtSync = (RHM_MoistureAdapter ~= nil and RHM_MoistureAdapter.isUsingExternalProvider ~= nil
        and RHM_MoistureAdapter.isUsingExternalProvider() == true)

    -- 0) Root crop harvester or trailer carrying a tracked root-crop batch (Dirt Tare / Bruised / Grade)
    local qMgr = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager
    if hitObjId ~= nil and hitObjId ~= 0 and g_currentMission ~= nil and g_currentMission.getNodeObject ~= nil
        and qMgr ~= nil and qMgr:getQualityMode() > 1 then
        local obj = resolveHitObject(hitObjId)
        if obj == nil and hitObjId ~= nil and hitObjId ~= 0
            and (g_currentMission == nil or hitObjId ~= g_currentMission.terrainRootNode) then
            obj = findActiveInfoTriggerSilo()
        end
        if obj ~= nil and obj.spec_fillUnit ~= nil and obj.getFillUnits ~= nil then
            local fillUnits = obj:getFillUnits()
            if fillUnits ~= nil then
                local isCombineObj = (obj.spec_rhm_Combine ~= nil)
                for i = 1, #fillUnits do
                    local fu = fillUnits[i]
                    if fu ~= nil and fu.fillLevel ~= nil and fu.fillLevel > 1.0 and fu.fillType ~= nil and fu.fillType ~= FillType.UNKNOWN then
                        local qMType = RHM_GrainQualityManager.resolveQualityMachineType(fu.fillType)
                        if qMType == "root" then
                            local fn, ft = resolveCropFillInfo(fu.fillType)
                            local imp, crk, moist = nil, nil, nil
                            if isCombineObj then
                                local cSpec = obj.spec_rhm_Combine
                                if cSpec.data == nil or cSpec.data.hasQualitySupport ~= false then
                                    imp = (cSpec.tankImpurityPct ~= nil and cSpec.tankImpurityPct)
                                        or (cSpec.data and cSpec.data.impurityPct) or 0.0
                                    crk = (cSpec.tankCrackedPct ~= nil and cSpec.tankCrackedPct)
                                        or (cSpec.data and cSpec.data.crackedPct) or 0.0
                                    moist = (cSpec.tankMoisturePct ~= nil and cSpec.tankMoisturePct > 0.1) and cSpec.tankMoisturePct
                                        or (cSpec.data and cSpec.data.moisture) or 19.0
                                end
                            else
                                local batch = (qMgr.getVehicleBatchForObject ~= nil)
                                    and (qMgr:getVehicleBatchForObject(obj, i) or qMgr:getFirstVehicleBatchForObject(obj))
                                    or (obj.uniqueId ~= nil and (qMgr:getVehicleBatch(obj.uniqueId, i) or qMgr:getFirstVehicleBatch(obj.uniqueId)))
                                    or nil
                                if batch ~= nil and batch.machineType == "root" then
                                    imp = batch.impurity or 0.0
                                    crk = batch.cracked or 0.0
                                    moist = (batch.moisture and batch.moisture > 0.1) and batch.moisture or 19.0
                                end
                            end
                            if imp ~= nil and crk ~= nil then
                                local sample = (mSys ~= nil) and mSys:sampleInto(spec._sample, tx, tz, fn, "root", false) or nil
                                local limitPct = (sample and sample.moistureLimitPct) or 22.0
                                local minDryPct = (sample and sample.moistureMinDryPct) or 14.0
                                local grade, priceMod = RHM_CombineMemory.computeCropQualityGrade(imp, crk, 0.0, limitPct, true)
                                r.mode = "grain"
                                r.valid = true
                                r.isContainer = true
                                r.isExternalSource = false
                                r.title = ft or fn or "Root Crop"
                                r.sourceTag = isCombineObj
                                    and string.upper(getL10n("rhm_probe_src_combine", "COMBINE"))
                                    or string.upper(getL10n("rhm_probe_src_trailer", "TRAILER"))
                                r.primaryLabel = getL10n("rhm_probe_unit_soil", "SOIL MOISTURE")
                                r.primaryPct = moist
                                r.limitPct = limitPct
                                r.minDryPct = minDryPct
                                r.hasQuality = true
                                r.impurityPct = imp
                                r.crackedPct = crk
                                r.grainGrade = grade
                                r.qualityPriceMod = priceMod
                                r.qualityMachineType = "root"
                                r.trendPerHour = 0.0
                                r.microText = "--"
                                r.forecastText = "--"
                                if grade == 1 or grade == 2 then
                                    r.statusBadge = getL10n("rhm_quality_class_" .. tostring(grade), "Class " .. tostring(grade))
                                    r.adviceText = getL10n("rhm_probe_adv_root_ok", "Clean load within standard limits")
                                    r.severity = 0
                                else
                                    r.statusBadge = getL10n("rhm_quality_class_" .. tostring(grade), "Class " .. tostring(grade))
                                    if (imp or 0) > (crk or 0) + 0.6 then
                                        r.adviceText = getL10n("rhm_probe_adv_root_dirt", "High dirt tare: raise cleaner fan / rollers")
                                    elseif (crk or 0) > (imp or 0) + 0.6 then
                                        r.adviceText = getL10n("rhm_probe_adv_root_bruise", "High bruising: reduce roller speed")
                                    else
                                        r.adviceText = getL10n("rhm_probe_adv_root_mixed", "Check cleaner airflow and roller speed")
                                    end
                                    r.severity = (grade == 3) and 2 or 3
                                end
                                return
                            else
                                r.valid = false
                                r.isContainer = true
                                r.title = ft or fn or "Root Crop"
                                r.sourceTag = isCombineObj
                                    and string.upper(getL10n("rhm_probe_src_combine", "COMBINE"))
                                    or string.upper(getL10n("rhm_probe_src_trailer", "TRAILER"))
                                r.statusBadge = "--"
                                r.primaryPct = 0.0
                                r.limitPct = 22.0
                                r.trendPerHour = 0.0
                                r.microText = "--"
                                r.forecastText = getL10n("rhm_probe_no_stored_data", "No quality record for this load")
                                r.adviceText = ""
                                r.severity = 1
                                return
                            end
                        end
                    end
                end
            end
        elseif obj ~= nil then
            local placeable = (obj.spec_silo ~= nil or obj.spec_siloExtension ~= nil) and obj or obj.placeable
            if placeable ~= nil and (placeable.spec_silo ~= nil or placeable.spec_siloExtension ~= nil) then
                local storages = collectPlaceableStorages(placeable)
                local siloLabel = (placeable.getName and placeable:getName())
                    or (g_i18n and g_i18n:hasText("category_silos") and g_i18n:getText("category_silos"))
                    or "SILO"
                local sourceTag = string.upper(tostring(siloLabel))
                local byFt = {}
                for _, st in ipairs(storages) do
                    local levels = (st.getFillLevels ~= nil and st:getFillLevels()) or st.fillLevels
                    if levels ~= nil then
                        for ftIdx, lvl in pairs(levels) do
                            if lvl ~= nil and lvl > 1.0 and ftIdx ~= nil and ftIdx ~= FillType.UNKNOWN then
                                local qMType = RHM_GrainQualityManager.resolveQualityMachineType(ftIdx)
                                if qMType == "root" then
                                    local b = nil
                                    if qMgr.getStorageBatchForObject ~= nil then
                                        b = qMgr:getStorageBatchForObject(st, ftIdx)
                                    else
                                        local sKey = qMgr:resolveStorageKey(st)
                                        b = (sKey ~= nil and qMgr.getStorageBatch ~= nil) and qMgr:getStorageBatch(sKey, ftIdx) or nil
                                    end
                                    local rec = byFt[ftIdx]
                                    if rec == nil then
                                        local fn, ft = resolveCropFillInfo(ftIdx)
                                        rec = {
                                            ftIdx = ftIdx,
                                            cropName = fn,
                                            cropTitle = ft or fn or "Root Crop",
                                            totalLiters = 0.0,
                                            batch = nil,
                                        }
                                        byFt[ftIdx] = rec
                                    end
                                    rec.totalLiters = rec.totalLiters + lvl
                                    if rec.batch == nil and b ~= nil then
                                        rec.batch = b
                                    end
                                end
                            end
                        end
                    end
                end
                local rootCandidates = {}
                for _, rec in pairs(byFt) do
                    table.insert(rootCandidates, rec)
                end
                if #rootCandidates > 0 then
                    table.sort(rootCandidates, function(a, b)
                        if a.totalLiters ~= b.totalLiters then return a.totalLiters > b.totalLiters end
                        return a.ftIdx < b.ftIdx
                    end)
                    local pages = {}
                    for _, c in ipairs(rootCandidates) do
                        local dispTitle = string.format("%s (%s)", c.cropTitle, formatSiloVolume(c.totalLiters))
                        local sample = (mSys ~= nil) and mSys:sampleInto(spec._sample, tx, tz, c.cropName, "root", false) or nil
                        local limitPct = (sample and sample.moistureLimitPct) or 22.0
                        local minDryPct = (sample and sample.moistureMinDryPct) or 14.0
                        if c.batch ~= nil then
                            local imp = c.batch.impurity or 0.0
                            local crk = c.batch.cracked or 0.0
                            local moist = (c.batch.moisture and c.batch.moisture > 0.1) and c.batch.moisture or 19.0
                            local grade, priceMod = RHM_CombineMemory.computeCropQualityGrade(imp, crk, 0.0, limitPct, true)
                            r.mode = "grain"
                            r.valid = true
                            r.isContainer = true
                            r.isExternalSource = false
                            r.title = dispTitle
                            r.sourceTag = sourceTag
                            r.primaryLabel = getL10n("rhm_probe_unit_soil", "SOIL MOISTURE")
                            r.primaryPct = moist
                            r.limitPct = limitPct
                            r.minDryPct = minDryPct
                            r.hasQuality = true
                            r.impurityPct = imp
                            r.crackedPct = crk
                            r.grainGrade = grade
                            r.qualityPriceMod = priceMod
                            r.qualityMachineType = "root"
                            r.trendPerHour = 0.0
                            r.microText = "--"
                            r.forecastText = "--"
                            r.statusBadge = getL10n("rhm_quality_class_" .. tostring(grade), "Class " .. tostring(grade))
                            if grade == 1 or grade == 2 then
                                r.adviceText = getL10n("rhm_probe_adv_root_ok", "Clean load within standard limits")
                                r.severity = 0
                            else
                                if imp > crk + 0.6 then
                                    r.adviceText = getL10n("rhm_probe_adv_root_dirt", "High dirt tare: raise cleaner fan / rollers")
                                elseif crk > imp + 0.6 then
                                    r.adviceText = getL10n("rhm_probe_adv_root_bruise", "High bruising: reduce roller speed")
                                else
                                    r.adviceText = getL10n("rhm_probe_adv_root_mixed", "Check cleaner airflow and roller speed")
                                end
                                r.severity = (grade == 3) and 2 or 3
                            end
                        else
                            r.valid = false
                            r.isContainer = true
                            r.hasQuality = false
                            r.title = dispTitle
                            r.sourceTag = sourceTag
                            r.statusBadge = "--"
                            r.primaryPct = 0.0
                            r.limitPct = limitPct
                            r.trendPerHour = 0.0
                            r.microText = "--"
                            r.forecastText = getL10n("rhm_probe_no_stored_data", "No quality record for this load")
                            r.adviceText = ""
                            r.severity = 1
                        end
                        table.insert(pages, cloneReadingShallow(r))
                    end
                    local firstPage = pages[1]
                    for k, v in pairs(firstPage) do
                        r[k] = v
                    end
                    r.isPersistent = true
                    r.siloPages = pages
                    r.siloPageIdx = 1
                    return
                end
            end
        end
    end

    -- 1) Spear probe in a Bale (straw / hay / grass silage bales)
    if hitObjId ~= nil and hitObjId ~= 0 and g_currentMission ~= nil and g_currentMission.getNodeObject ~= nil then
        local obj = g_currentMission:getNodeObject(hitObjId)
        if obj ~= nil and obj.spec_fillUnit == nil and obj.getFillType ~= nil then
            local ftIdx = obj:getFillType()
            local fn, ft = resolveCropFillInfo(ftIdx)
            if fn ~= nil and isProbeableWindrowOrBaleFillType(fn, true) then
                local overrideMoisture = nil
    local usedExtObj = false
                if isExtSync and RHM_MoistureAdapter ~= nil and RHM_MoistureAdapter.getObjectMoisture ~= nil then
                    local extObj = RHM_MoistureAdapter.getObjectMoisture(obj, ftIdx)
                    if extObj ~= nil and extObj > 0 then
                        overrideMoisture = extObj
                    end
                end
                local baleTag = string.upper(getL10n("rhm_probe_src_bale", "BALE"))
                if self:populateCropReading(
                    spec, mSys, tx, tz, fn, ft, ftIdx,
                    baleTag, true, true, overrideMoisture, isExtSync, true
                ) then
                    return
                end
            end
        end
    end

    -- 2) Spear probe in a ground Windrow / Swath (straw, grass, hay, swath cereals)
    if DensityMapHeightUtil ~= nil and DensityMapHeightUtil.getFillTypeAtLine ~= nil then
        local ftIdx = DensityMapHeightUtil.getFillTypeAtLine(tx, ty + 0.6, tz, tx, ty - 0.6, tz, 0.35)
        if ftIdx ~= nil and ftIdx ~= FillType.UNKNOWN then
            local fn, ft = resolveCropFillInfo(ftIdx)
            if fn ~= nil and isProbeableWindrowOrBaleFillType(fn, false) then
                local windrowTag = string.upper(getL10n("rhm_probe_src_windrow", "WINDROW"))
                if self:populateCropReading(
                    spec, mSys, tx, tz, fn, ft, ftIdx,
                    windrowTag, true, false, nil, isExtSync, true
                ) then
                    return
                end
            end
        end
    end

    -- 3) Topsoil moisture measurement
    r.mode = "soil"
    r.valid = true
    r.isContainer = false
    r.isExternalSource = false
    r.primaryLabel = getL10n("rhm_probe_unit_soil", "SOIL MOISTURE")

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
    local minDryPct = (sample and sample.moistureMinDryPct) or 14.0
    local soilFrost = (sample and sample.soilFrost) or 0.0
    local soilState = (sample and sample.soilState) or "optimal"
    local soilTypeIdx = (sample and sample.soilTypeIdx) or 0
    local clodFactor = (RHM_MoistureSystem and RHM_MoistureSystem.getSoilClodFactor and RHM_MoistureSystem.getSoilClodFactor(soilTypeIdx)) or 1.0
    local wetDragPct = math.min(35.0, math.max(0.0, soilPct - limitPct) * 2.5)
    local dryDragPct = (minDryPct > 0.0 and soilPct < minDryPct) and math.min(28.0, (minDryPct - soilPct) * 4.5 * clodFactor) or 0.0
    local frostDragPct = (soilFrost >= 0.25) and math.min(50.0, (soilFrost - 0.20) * 62.5) or 0.0
    -- Matches RHM_LoadCalculator pSoil U-shaped share drag + frost resistance 1:1
    local dragPct = math.max(wetDragPct, dryDragPct) + frostDragPct

    local fieldPrefixUpper = string.upper(getL10n("rhm_probe_field_prefix", "Field"))
    r.soilTypeText = getL10n(SOIL_TYPE_LABELS[soilTypeIdx] or "rhm_probe_soiltype_loam", "Loam")
    r.title = (r.fieldId > 0)
        and string.format("%s #%d (%s)", getL10n("rhm_probe_field_prefix", "Field"), r.fieldId, r.soilTypeText)
        or string.format("%s (%s)", getL10n("rhm_probe_topsoil", "Topsoil"), r.soilTypeText)
    r.sourceTag = (r.fieldId > 0) and string.format("%s #%d", fieldPrefixUpper, r.fieldId) or string.upper(getL10n("rhm_probe_badge_soil", "SOIL"))
    r.primaryPct = soilPct
    r.limitPct = limitPct
    r.minDryPct = minDryPct
    r.soilFrost = soilFrost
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

    if soilState == "frozen" then
        r.adviceText = getL10n("rhm_probe_soil_frozen", "Frozen ground! High share drag & severe root damage risk")
        r.statusBadge = getL10n("rhm_probe_badge_frozen", "FROZEN")
        r.severity = 4
    elseif soilState == "muddy" or soilPct > 30.0 then
        r.adviceText = getL10n("rhm_probe_soil_muddy", "Muddy! High share drag & mud clog risk")
        r.statusBadge = getL10n("rhm_probe_badge_muddy", "MUDDY")
        r.severity = 3
    elseif soilState == "sticky" or soilPct > limitPct then
        r.adviceText = getL10n("rhm_probe_soil_sticky", "Sticky soil - open root cleaner turbines")
        r.statusBadge = getL10n("rhm_probe_badge_sticky", "STICKY")
        r.severity = 2
    elseif soilState == "dry" and minDryPct > 0.0 and soilPct < minDryPct then
        r.adviceText = getL10n("rhm_probe_soil_overdry", "Baked dry ground — hard clods increase drag & root breakage")
        r.statusBadge = getL10n("rhm_probe_badge_dry", "DRY")
        r.severity = 1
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
-- LIVE 3D BACKLIT LCD DISPLAY (RIGID SCENEGRAPH 7-SEGMENT MESHES, ZERO LAG)
-- ----------------------------------------------------------------------------

-- Standard 7-segment truth tables: a(1), b(2), c(3), d(4), e(5), f(6), g(7)
local SEG_PATTERNS = {
    [0]  = { true,  true,  true,  true,  true,  true,  false },
    [1]  = { false, true,  true,  false, false, false, false },
    [2]  = { true,  true,  false, true,  true,  false, true  },
    [3]  = { true,  true,  true,  true,  false, false, true  },
    [4]  = { false, true,  true,  false, false, true,  true  },
    [5]  = { true,  false, true,  true,  false, true,  true  },
    [6]  = { true,  false, true,  true,  true,  true,  true  },
    [7]  = { true,  true,  true,  false, false, false, false },
    [8]  = { true,  true,  true,  true,  true,  true,  true  },
    [9]  = { true,  true,  true,  true,  false, true,  true  },
    [-1] = { false, false, false, false, false, false, true  }, -- '-'
    [-2] = { false, false, false, false, false, false, false }, -- blank
}

-- 6-frame perimeter chase for active scan feedback
local SCAN_CHASE = {
    { true,  false, false, false, false, false, false },
    { false, true,  false, false, false, false, false },
    { false, false, true,  false, false, false, false },
    { false, false, false, true,  false, false, false },
    { false, false, false, false, true,  false, false },
    { false, false, false, false, false, true,  false },
}

local function applyDigitPattern(segNodes, pattern)
    if segNodes == nil then return end
    for i = 1, 7 do
        local node = segNodes[i]
        if node ~= nil and entityExists(node) then
            setVisibility(node, pattern[i] == true)
        end
    end
end

function RHM_HandToolMoistureMeter:updateProbeLcd3D(spec)
    local l3 = spec and spec.lcd3d
    if l3 == nil or l3.digits[1][1] == nil then
        return
    end

    local isSoil = (spec.mode == "soil")
    local d0, d1, d2 = -1, -1, -1
    local showDot = true
    local showPct = true
    local barCount = 0
    local statusIdx = 0
    local scanFrame = 0

    if spec.isScanning then
        local elapsed = spec.scanElapsedMs or 0
        local prog = math.max(0.0, math.min(1.0, elapsed / math.max(1, spec.scanDurationMs)))
        scanFrame = (math.floor(elapsed / 120) % 6) + 1
        barCount = math.max(1, math.min(8, math.floor(prog * 8.0 + 0.99)))
        showDot = false
        showPct = false
        local key = string.format("S:%d:%d", scanFrame, barCount)
        if l3.lastKey == key then
            return
        end
        l3.lastKey = key

        applyDigitPattern(l3.digits[1], SCAN_CHASE[scanFrame])
        applyDigitPattern(l3.digits[2], SCAN_CHASE[((scanFrame + 1) % 6) + 1])
        applyDigitPattern(l3.digits[3], SCAN_CHASE[((scanFrame + 3) % 6) + 1])
    elseif spec.hasReading then
        local r = spec.reading
        if r.valid then
            local tenthsTotal = math.floor(math.max(0.0, math.min(99.9, r.primaryPct)) * 10.0 + 0.5)
            local tens = math.floor(tenthsTotal / 100)
            local ones = math.floor((tenthsTotal % 100) / 10)
            local tenths = tenthsTotal % 10
            d0 = (tens > 0) and tens or -2
            d1 = ones
            d2 = tenths
            showDot = true
            showPct = true

            local readingIsSoil = (r.mode == "soil")
            local minScale, maxScale = 5.0, 32.0
            if r.limitPct > 45.0 then
                minScale, maxScale = 30.0, 88.0
            elseif readingIsSoil or r.limitPct > 25.0 then
                minScale, maxScale = 10.0, 48.0
            end
            local frac = math.max(0.0, math.min(1.0, (r.primaryPct - minScale) / (maxScale - minScale)))
            barCount = math.max(1, math.min(8, math.floor(frac * 8.0 + 0.5)))

            if readingIsSoil then
                if r.severity == 4 or r.severity == 3 then
                    statusIdx = 4 -- FROZEN / MUD
                elseif r.severity == 2 then
                    statusIdx = 3 -- STKY
                elseif r.soilState == "dry" then
                    statusIdx = 1 -- DRY
                else
                    statusIdx = 2 -- OPT
                end
            else
                if (r.minDryPct or 0) > 0 and r.primaryPct < r.minDryPct then
                    statusIdx = 1 -- DRY (over-dry grain)
                elseif r.severity == 3 then
                    statusIdx = 4 -- WET
                elseif r.severity >= 1 then
                    statusIdx = 3 -- DAMP
                elseif r.primaryPct < (r.limitPct - 2.0) then
                    statusIdx = 1 -- DRY
                else
                    statusIdx = 2 -- OPT
                end
            end
        else
            d0, d1, d2 = -1, -1, -1
            showDot = false
            showPct = false
        end

        local key = string.format("R:%d:%d:%d:%d:%d:%d", d0, d1, d2, showDot and 1 or 0, barCount, statusIdx)
        if l3.lastKey == key then
            return
        end
        l3.lastKey = key

        applyDigitPattern(l3.digits[1], SEG_PATTERNS[d0] or SEG_PATTERNS[-1])
        applyDigitPattern(l3.digits[2], SEG_PATTERNS[d1] or SEG_PATTERNS[-1])
        applyDigitPattern(l3.digits[3], SEG_PATTERNS[d2] or SEG_PATTERNS[-1])
    else
        local key = "IDLE"
        if l3.lastKey == key then
            return
        end
        l3.lastKey = key
        applyDigitPattern(l3.digits[1], SEG_PATTERNS[-1])
        applyDigitPattern(l3.digits[2], SEG_PATTERNS[-1])
        applyDigitPattern(l3.digits[3], SEG_PATTERNS[-1])
        showDot = true
        showPct = true
        barCount = 0
        statusIdx = 0
    end

    if l3.dot ~= nil and entityExists(l3.dot) then
        setVisibility(l3.dot, showDot)
    end
    if l3.pct ~= nil and entityExists(l3.pct) then
        setVisibility(l3.pct, showPct)
    end
    for i = 1, 8 do
        local bn = l3.bars[i]
        if bn ~= nil and entityExists(bn) then
            setVisibility(bn, i <= barCount)
        end
    end
    for i = 1, 4 do
        local sn = l3.status[i]
        if sn ~= nil and entityExists(sn) then
            setVisibility(sn, i == statusIdx)
        end
    end
end
