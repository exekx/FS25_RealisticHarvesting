-- EN: Non-blocking HUD notification and onboarding tutorial manager for Realistic Harvesting.
--     Renders sleek in-game notifications with dark translucent rounded background and neon accents.
--     Features cascading tutorial hints with cooldowns and persistent seen-flags across saves.
-- UA: Неблокуючий менеджер сповіщень та навчальних підказок для Realistic Harvesting.
--     Відображає стильні напівпрозорі сповіщення із закругленими кутами та неоновим акцентом.
--     Підтримує каскадні підказки з кулдауном і збереженням прапорців перегляду між сесіями.

RHM_NotificationManager = {}
RHM_NotificationManager.INSTANCE = nil

local NotificationManager_mt = Class(RHM_NotificationManager)

-- EN: Visual constants unified with RHM Draggable HUD and Calibration Terminal
-- UA: Візуальні константи, уніфіковані з RHM Draggable HUD та терміналом калібрування
local COLOR_BG = {0.0, 0.0, 0.0, 0.72}               -- Pure deep black glass (72% opacity, matching game HUD)
local COLOR_ACCENT = (RHM_UIColors and RHM_UIColors.GREEN) or {0.61, 0.85, 0.15, 1.0}        -- Authentic game HUD green accent
local COLOR_DIVIDER = {1.00, 1.00, 1.00, 0.10}       -- Subtle metallic divider
local COLOR_TITLE = (RHM_UIColors and RHM_UIColors.GREEN) or {0.61, 0.85, 0.15, 1.0}         -- Authentic game HUD green title
local COLOR_TEXT = (RHM_UIColors and RHM_UIColors.WHITE) or {1.00, 1.00, 1.00, 1.0}          -- High-readability clean white
local COLOR_OK = (RHM_UIColors and RHM_UIColors.WHITE) or {1.00, 1.00, 1.00, 1.0}            -- Action prompt text
local COLOR_BUTTON_BG = {0.0, 0.0, 0.0, 0.40}        -- Action button badge
local COLOR_BUTTON_BORDER = {1.00, 1.00, 1.00, 0.12} -- Action button border

local FALLBACK_PROBE_BG    = { 0.0097, 0.0097, 0.0097, 0.84 }
local FALLBACK_PROBE_GREEN = { 0.24, 0.46, 0.00, 1.0 }
local FALLBACK_PROBE_AMBER = { 1.00, 0.43, 0.00, 1.0 }

local function getProbeL10n(key, fallback)
    if g_i18n ~= nil and g_i18n.hasText ~= nil and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback or key
end

local function getProbeNativePalette()
    local active = (HUD ~= nil and HUD.COLOR ~= nil and HUD.COLOR.ACTIVE)
    local avail  = (HUD ~= nil and HUD.COLOR ~= nil and HUD.COLOR.AVAILABLE)
    local bg     = (HUD ~= nil and HUD.COLOR ~= nil and HUD.COLOR.BACKGROUND)
    return bg or FALLBACK_PROBE_BG,
           active or FALLBACK_PROBE_GREEN,
           avail or FALLBACK_PROBE_AMBER
end

local function getProbeSeverityColor(severity)
    local _, green, amber = getProbeNativePalette()
    if severity == 4 then
        return 0.42, 0.86, 1.0
    elseif severity == 3 then
        return 0.78, 0.06, 0.06
    elseif severity == 2 then
        return 0.95, 0.28, 0.02
    elseif severity == 1 then
        return amber[1], amber[2], amber[3]
    end
    return green[1], green[2], green[3]
end

function RHM_NotificationManager.new(modDirectory, settings)
    local self = setmetatable({}, NotificationManager_mt)

    self.modDirectory = modDirectory or g_currentModDirectory
    self.settings = settings
    self.activeNotification = nil
    self.cooldownTimer = 2000 -- 2s initial silence after loading game
    self.cooldownDurationMs = 45000 -- 45s between tutorial hints to prevent spam
    self.seenTutorials = RHM_NotificationManager.seenTutorials or {}
    RHM_NotificationManager.seenTutorials = self.seenTutorials

    self.cumulativeTier1HarvestTime = 0
    self.harvestActiveRunTime = 0

    self.roundedOverlay = nil
    self.roundedUVs = nil
    self.rectOverlay = nil
    self.notificationCloseGlyph = nil
    self.notificationCloseGlyphWidth = nil
    self.notificationCloseGlyphHeight = nil
    self.notificationCloseGlyphInputMode = nil

    self.mouseButtonDownLast = false
    self.gamepadButtonDownLast = false

    self._probeBgColor = { 0.0097, 0.0097, 0.0097, 0.84 }
    self.probeGrainIconOverlay = nil
    self.probeSoilIconOverlay = nil
    self.probeCloseGlyph = nil
    self.probeCloseGlyphWidth = nil
    self.probeCloseGlyphHeight = nil
    self.probeCloseGlyphInputMode = nil

    return self
end

function RHM_NotificationManager:load()
    if not self.roundedOverlay then
        local panelTexturePath = Utils.getFilename("textures/rhm_atlas.dds", self.modDirectory)
        self.roundedOverlay = Overlay.new(panelTexturePath, 0, 0, 1, 1)

        local pxUVs = {
            topLeft     = {  0, 384,  5,  5 },
            top         = {  5, 384, 54,  5 },
            topRight    = { 59, 384,  5,  5 },
            left        = {  0, 389,  5, 54 },
            center      = {  5, 389, 54, 54 },
            right       = { 59, 389,  5, 54 },
            bottomLeft  = {  0, 443,  5,  5 },
            bottom      = {  5, 443, 54,  5 },
            bottomRight = { 59, 443,  5,  5 }
        }
        self.roundedUVs = {}
        for key, coords in pairs(pxUVs) do
            self.roundedUVs[key] = GuiUtils.getUVs(coords, {1024, 1024})
        end
    end

    if not self.rectOverlay then
        local atlasPath = Utils.getFilename("textures/rhm_atlas.dds", self.modDirectory)
        local bgUVs = GuiUtils.getUVs({516, 260, 56, 56}, {1024, 1024})
        self.rectOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
        if bgUVs then
            self.rectOverlay:setUVs(bgUVs)
        end
    end

    if not self.probeGrainIconOverlay then
        local atlasPath = Utils.getFilename("textures/rhm_atlas.dds", self.modDirectory)
        self.probeGrainIconOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
        self.probeGrainIconOverlay:setUVs(GuiUtils.getUVs({192, 256, 64, 64}, {1024, 1024}))
    end

    if not self.probeSoilIconOverlay then
        local atlasPath = Utils.getFilename("textures/rhm_atlas.dds", self.modDirectory)
        self.probeSoilIconOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
        self.probeSoilIconOverlay:setUVs(GuiUtils.getUVs({64, 320, 64, 64}, {1024, 1024}))
    end

    addConsoleCommand("rhm_hint",
        "Show a tutorial hint manually [welcome|overload|loss|moisture|headland|upgrade|hud|trip|chopper|"
        .. "calib_warn|calib_ok|weed|slope|wear|clog|quality|strategies|probe|overdry|sticky_soil|contract_tier]",
        "consoleCommandShowHint", self)
    addConsoleCommand("rhm_reset_hints", "Reset seen tutorial hints so they appear again", "consoleCommandResetHints", self)
end

function RHM_NotificationManager:delete()
    removeConsoleCommand("rhm_hint")
    removeConsoleCommand("rhm_reset_hints")

    if self.roundedOverlay then
        self.roundedOverlay:delete()
        self.roundedOverlay = nil
    end
    self.roundedUVs = nil
    if self.rectOverlay then
        self.rectOverlay:delete()
        self.rectOverlay = nil
    end
    if self.notificationCloseGlyph then
        self.notificationCloseGlyph:delete()
        self.notificationCloseGlyph = nil
        self.notificationCloseGlyphWidth = nil
        self.notificationCloseGlyphHeight = nil
        self.notificationCloseGlyphInputMode = nil
    end
    if self.probeGrainIconOverlay then
        self.probeGrainIconOverlay:delete()
        self.probeGrainIconOverlay = nil
    end
    if self.probeSoilIconOverlay then
        self.probeSoilIconOverlay:delete()
        self.probeSoilIconOverlay = nil
    end
    if self.probeCloseGlyph then
        self.probeCloseGlyph:delete()
        self.probeCloseGlyph = nil
        self.probeCloseGlyphWidth = nil
        self.probeCloseGlyphHeight = nil
        self.probeCloseGlyphInputMode = nil
    end

    self.activeNotification = nil
end

function RHM_NotificationManager:scalePixelToScreenWidth(pixel)
    local screenW = g_screenWidth or 1920
    return (pixel or 0) / screenW
end

function RHM_NotificationManager:scalePixelToScreenHeight(pixel)
    local screenH = g_screenHeight or 1080
    return (pixel or 0) / screenH
end

function RHM_NotificationManager:snapScreenRect(x, y, width, height)
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local snappedX = math.floor(x * screenW + 0.5) / screenW
    local snappedY = math.floor(y * screenH + 0.5) / screenH
    local snappedWidth = math.max(math.floor(width * screenW + 0.5) / screenW, 1 / screenW)
    local snappedHeight = math.max(math.floor(height * screenH + 0.5) / screenH, 1 / screenH)
    return snappedX, snappedY, snappedWidth, snappedHeight
end

function RHM_NotificationManager:consoleCommandShowHint(name)
    name = tostring(name or "welcome"):upper():gsub("%s+", "")
    if name == "" or name == "WELCOME" or name == "1" then
        local title = "REALISTIC HARVESTING"
        local msg = g_i18n:hasText("rhm_tut_welcome_msg") and g_i18n:getText("rhm_tut_welcome_msg") or
            "Harvesting speed is now dynamically controlled by crop density, engine power, and moisture. Press Right Shift + K to open " .. "the combine calibration terminal."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: WELCOME"
    elseif name == "OVERLOAD" or name == "2" then
        local title = g_i18n:hasText("rhm_tut_overload_title") and g_i18n:getText("rhm_tut_overload_title") or "ENGINE OVERLOAD"
        local msg = g_i18n:hasText("rhm_tut_overload_msg") and g_i18n:getText("rhm_tut_overload_msg") or
            "The combine is operating at peak capacity! The hydrostatic drive automatically slows down to protect the drum. " ..
            "Raise the cutter or reduce width to relieve pressure."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: OVERLOAD"
    elseif name == "LOSS" or name == "3" then
        local title = g_i18n:hasText("rhm_tut_loss_title") and g_i18n:getText("rhm_tut_loss_title") or "CROP LOSS"
        local msg = g_i18n:hasText("rhm_tut_loss_msg") and g_i18n:getText("rhm_tut_loss_msg") or
            "Excessive crop loss detected! Rotor speed, fan airflow, or sieve openings are misaligned for this crop. Press " .. "Right Shift + K to adjust your calibration settings."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: LOSS"
    elseif name == "MOISTURE" or name == "4" then
        local title = g_i18n:hasText("rhm_tut_moisture_title") and g_i18n:getText("rhm_tut_moisture_title") or "HIGH MOISTURE"
        local msg = g_i18n:hasText("rhm_tut_moisture_msg") and g_i18n:getText("rhm_tut_moisture_msg") or
            "Damp straw and grain require significantly more horsepower to thresh, reducing your harvesting speed and increasing " ..
            "loss risk. Harvest during dry conditions for optimal efficiency."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: MOISTURE"
    elseif name == "HEADLAND" or name == "5" then
        local title = g_i18n:hasText("rhm_tut_headland_title") and g_i18n:getText("rhm_tut_headland_title") or "WORKING SPEED MEMORY"
        local msg = g_i18n:hasText("rhm_tut_headland_msg") and g_i18n:getText("rhm_tut_headland_msg") or
            "The combine automatically remembers your cruising harvest speed across field turns. When lowering the header for " ..
            "the next row, it will smoothly accelerate back to this speed."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: HEADLAND"
    elseif name == "UPGRADE" or name == "UPGRADE_TIERS" or name == "6" then
        local title = g_i18n:hasText("rhm_tut_upgrade_title") and g_i18n:getText("rhm_tut_upgrade_title") or "UPGRADE PACKAGES"
        local msg = g_i18n:hasText("rhm_tut_upgrade_msg") and g_i18n:getText("rhm_tut_upgrade_msg") or
            "Harvester upgrade packages are available at the vehicle shop: Tier 2 (Loss Sensors), Tier 3 (Yield & Moisture " ..
            "Telemetry), and Tier 4 (Auto-Optimize Pro)."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: UPGRADE"
    elseif name == "HUD" or name == "HUD_DRAG" or name == "7" then
        local title = g_i18n:hasText("rhm_tut_hud_drag_title") and g_i18n:getText("rhm_tut_hud_drag_title") or "INTERACTIVE HUD"
        local msg = g_i18n:hasText("rhm_tut_hud_drag_msg") and g_i18n:getText("rhm_tut_hud_drag_msg") or
            "Press Middle Mouse Button (MMB) to unlock the cursor, then hold Left Mouse Button (LMB) to drag the HUD or snap it " .. "beneath the F1 menu and screen edges."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: HUD_DRAG"
    elseif name == "TRIP" or name == "TRIP_COUNTER" or name == "8" then
        local title = g_i18n:hasText("rhm_tut_trip_title") and g_i18n:getText("rhm_tut_trip_title") or "FIELD JOB COUNTER"
        local msg = g_i18n:hasText("rhm_tut_trip_msg") and g_i18n:getText("rhm_tut_trip_msg") or
            "Press Right Shift + J to view your field yield summary, financial loss analysis, and fleet status. To quickly reset the " ..
            "counter for a new field, hold Right Shift + R for 1 second in the cab!"
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: TRIP_COUNTER"
    elseif name == "CHOPPER" or name == "STRAW_CHOPPER" or name == "9" then
        local title = g_i18n:hasText("rhm_tut_chopper_title") and g_i18n:getText("rhm_tut_chopper_title") or "STRAW CHOPPER POWER"
        local msg = g_i18n:hasText("rhm_tut_chopper_msg") and g_i18n:getText("rhm_tut_chopper_msg") or
            "Chopping straw consumes an extra 15-20% of engine power compared to swathing. If you need more harvesting speed on " .. "dense crops, switch to laying a swath."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: STRAW_CHOPPER"
    elseif name == "CALIB_WARN" or name == "CALIBRATION_WARN" or name == "10" then
        local title = g_i18n:hasText("rhm_tut_calib_warn_title") and g_i18n:getText("rhm_tut_calib_warn_title") or "COMBINE CALIBRATION"
        local msg = string.format(g_i18n:hasText("rhm_tut_calib_warn_msg") and g_i18n:getText("rhm_tut_calib_warn_msg") or
            "The combine is not yet calibrated for %s! Operating with unadjusted clearance, rotor speed, or sieves causes extra " ..
            "engine load and severe grain losses. Press Right Shift + K to adjust your settings.", "WHEAT")
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: CALIBRATION_WARN"
    elseif name == "CALIB_OK" or name == "CALIBRATION_OK" or name == "11" then
        local title = g_i18n:hasText("rhm_tut_calib_ok_title") and g_i18n:getText("rhm_tut_calib_ok_title") or "OPTIMAL CALIBRATION VERIFIED"
        local msg = string.format(g_i18n:hasText("rhm_tut_calib_ok_msg") and g_i18n:getText("rhm_tut_calib_ok_msg") or
            "All combine threshing and cleaning mechanisms are calibrated within optimal tolerance for %s. Operating at maximum " .. "efficiency!", "WHEAT")
        self:showNotification(title, msg, 6000, false)
        return "Displayed hint: CALIBRATION_OK"
    elseif name == "WEED" or name == "WEED_LOAD" or name == "12" then
        local title = g_i18n:hasText("rhm_tut_weed_title") and g_i18n:getText("rhm_tut_weed_title") or "WEED RESISTANCE"
        local msg = g_i18n:hasText("rhm_tut_weed_msg") and g_i18n:getText("rhm_tut_weed_msg") or
            "Dense green weed patches under the cutterbar significantly increase cutting resistance and drum drag (+15-25% " ..
            "load). The speed controller slows down automatically to prevent intake clogging."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: WEED_RESISTANCE"
    elseif name == "SLOPE" or name == "SLOPE_LOSS" or name == "13" then
        local title = g_i18n:hasText("rhm_tut_slope_title") and g_i18n:getText("rhm_tut_slope_title") or "SLOPE CROP LOSS"
        local msg = g_i18n:hasText("rhm_tut_slope_msg") and g_i18n:getText("rhm_tut_slope_msg") or
            "Operating on hillside slopes tilts the cleaning shoe, causing grain to pool on one side of the chaffer and cascade " ..
            "out with the chaff. Reduce ground speed on cross-slopes to minimize losses."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: SLOPE_LOSS"
    elseif name == "WEAR" or name == "WEAR_LOSS" or name == "14" then
        local title = g_i18n:hasText("rhm_tut_wear_title") and g_i18n:getText("rhm_tut_wear_title") or "CUTTER & KNIFE WEAR"
        local msg = g_i18n:hasText("rhm_tut_wear_msg") and g_i18n:getText("rhm_tut_wear_msg") or
            "Worn cutterbar knife sections and dull threshing elements increase intake drag and cause grain shattering losses at " ..
            "the header. Service your machinery at the workshop to restore peak performance."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: WEAR_LOSS"
    elseif name == "CLOG" or name == "CLOGGING" or name == "15" then
        local title = g_i18n:hasText("rhm_tut_clog_title") and g_i18n:getText("rhm_tut_clog_title") or "FEEDER CLOGGING"
        local msg = g_i18n:hasText("rhm_tut_clog_msg") and g_i18n:getText("rhm_tut_clog_msg") or
            "Prolonged overload or wet/weedy crops can trigger the slip clutch or jam the feeder. Stop completely and hold Right Shift + B to reverse and clear it."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: CLOGGING_INTRO"
    elseif name == "QUALITY" or name == "GRAIN_QUALITY" or name == "16" then
        local title = g_i18n:hasText("rhm_tut_quality_title") and g_i18n:getText("rhm_tut_quality_title") or "GRAIN QUALITY & GRADING"
        local msg = g_i18n:hasText("rhm_tut_quality_msg") and g_i18n:getText("rhm_tut_quality_msg") or
            "Harvested grain, roots, and grapes/olives are tracked as Classes 1–4 (+5% / 0% / -8% / -16% at sale). Quality blends cleanly through trailers and silos."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: GRAIN_QUALITY"
    elseif name == "STRATEGIES" or name == "ASYM_STRATEGIES" or name == "17" then
        local title = g_i18n:hasText("rhm_tut_strategies_title") and g_i18n:getText("rhm_tut_strategies_title") or "COUPLED CALIBRATION & STRATEGIES"
        local msg = g_i18n:hasText("rhm_tut_strategies_msg") and g_i18n:getText("rhm_tut_strategies_msg") or
            "Rotor/concave and fan/sieve sliders interact: tighter threshing cuts loss but raises cracked grain; "
            .. "stronger airflow cleans trash but risks blow-over. Tier 3 shows +/- Advisor hints; "
            .. "Tier 4 adds Balanced, Quality, and Max Throughput strategies with Auto-Trim."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: ASYM_STRATEGIES"
    elseif name == "PROBE" or name == "HANDHELD_PROBE" or name == "18" then
        local title = g_i18n:hasText("rhm_tut_probe_title") and g_i18n:getText("rhm_tut_probe_title") or "MOISTURE & QUALITY PROBE"
        local msg = g_i18n:hasText("rhm_tut_probe_msg") and g_i18n:getText("rhm_tut_probe_msg") or
            "Hold Left Mouse Button to scan standing crops, combine hoppers, trailers, silos, soil, or windrows. The grain meter also reads Quality Class, Trash %, and Cracked % in storage."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: HANDHELD_PROBE"
    elseif name == "OVERDRY" or name == "OVERDRY_CROP" or name == "19" then
        local title = g_i18n:hasText("rhm_tut_overdry_title") and g_i18n:getText("rhm_tut_overdry_title") or "OVER-DRY CROP RISK"
        local msg = g_i18n:hasText("rhm_tut_overdry_msg") and g_i18n:getText("rhm_tut_overdry_msg") or
            "Crop moisture dropped below the safe drying floor! Over-dry kernels shatter and crack more easily. Lower rotor RPM or open the concave slightly in Shift+K."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: OVERDRY_CROP"
    elseif name == "STICKY_SOIL" or name == "STICKY" or name == "20" then
        local title = g_i18n:hasText("rhm_tut_sticky_soil_title") and g_i18n:getText("rhm_tut_sticky_soil_title") or "STICKY WET SOIL"
        local msg = g_i18n:hasText("rhm_tut_sticky_soil_msg") and g_i18n:getText("rhm_tut_sticky_soil_msg") or
            "Wet soil clings to tubers and roots, raising Dirt Tare % and dragging down Quality Class. Wait for drier soil or increase cleaning blower/roller speed."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: STICKY_SOIL"
    elseif name == "CONTRACT_TIER" or name == "CONTRACT" or name == "21" then
        local title = g_i18n:hasText("rhm_tut_contract_tier_title") and g_i18n:getText("rhm_tut_contract_tier_title") or "CONTRACT COMBINE PACKAGE"
        local msg = g_i18n:hasText("rhm_tut_contract_tier_msg") and g_i18n:getText("rhm_tut_contract_tier_msg") or
            "Borrowed contract combines spawn with their own electronics package (Tier 1–4). Contract grain is protected from elevator quality bonuses and penalties."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: CONTRACT_TIER"
    else
        return "Unknown hint name. Available: welcome, overload, loss, moisture, headland, upgrade, hud, trip, chopper, "
            .. "calib_warn, calib_ok, weed, slope, wear, clog, quality, strategies, probe, overdry, sticky_soil, contract_tier (or 1..21)"
    end
end

function RHM_NotificationManager:consoleCommandResetHints()
    self.seenTutorials = {}
    RHM_NotificationManager.seenTutorials = self.seenTutorials
    self.cooldownTimer = 0
    if self.settings and self.settings.save then
        self.settings:save()
    end
    rhm_log("RHM [NotificationManager]: Reset all seen tutorials via console command")
    return "All tutorial hints have been reset and will trigger naturally again."
end

---EN: Word-wrapper with fallback character estimation
function RHM_NotificationManager:wrapText(text, maxWidth, textSize)
    local maxW = math.max(maxWidth or 0.2, 0.1)
    local words = {}
    for word in tostring(text or ""):gmatch("%S+") do
        table.insert(words, word)
    end

    local lines = {}
    local currentLine = ""

    local hasGetTextWidth = (getTextWidth ~= nil)
    for _, word in ipairs(words) do
        local candidate = (currentLine == "") and word or (currentLine .. " " .. word)
        local widthOk = true
        if hasGetTextWidth then
            local tw = getTextWidth(textSize, candidate)
            if tw and tw > 0 then
                widthOk = (tw <= maxW)
            else
                widthOk = (#candidate * textSize * 0.45 <= maxW)
            end
        else
            widthOk = (#candidate * textSize * 0.45 <= maxW)
        end

        if currentLine == "" or widthOk then
            currentLine = candidate
        else
            table.insert(lines, currentLine)
            currentLine = word
        end
    end

    if currentLine ~= "" then
        table.insert(lines, currentLine)
    end

    return lines
end

---EN: Displays a notification modal
---UA: Відображає модальне вікно сповіщення
function RHM_NotificationManager:showNotification(title, text, durationMs, isTutorial, tutorialKey)
    local rawTitle = tostring(title or ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    local rawText = tostring(text or ""):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")

    if rawText == "" then
        self:dismissNotification()
        return
    end

    local formattedTitle = nil
    if rawTitle ~= "" then
        if rawTitle:upper() == "RHM" or rawTitle == "" then
            rawTitle = "REALISTIC HARVESTING"
        elseif rawTitle:upper() == "RHM [AI]" then
            rawTitle = "REALISTIC HARVESTING [AI]"
        end

        if utf8ToUpper ~= nil then
            formattedTitle = utf8ToUpper(rawTitle)
        else
            formattedTitle = string.upper(rawTitle)
        end
    end

    local parsedDuration = tonumber(durationMs) or 0
    local isPersistent = parsedDuration <= 0
    local displayDuration = isPersistent and 60000 or math.max(parsedDuration, 4000)

    -- Pre-calculate layout & wrapped lines ONCE to avoid garbage collection in draw loop
    local panelWidth = math.max(0.24, self:scalePixelToScreenWidth(460))
    local padding = self:scalePixelToScreenWidth(18)
    local fullTextWidth = panelWidth - (padding * 2)

    local titleTextSize = self:scalePixelToScreenHeight(17)
    local titleLineHeight = self:scalePixelToScreenHeight(21)
    local textSize = self:scalePixelToScreenHeight(13.5)
    local lineHeight = self:scalePixelToScreenHeight(18.5)

    local padTop = self:scalePixelToScreenHeight(12)
    local gapAfterTitle = self:scalePixelToScreenHeight(7)
    local titleDividerHeight = math.max(self:scalePixelToScreenHeight(1.5), 1 / (g_screenHeight or 1080))
    local gapAfterTopDivider = self:scalePixelToScreenHeight(9)
    local gapBeforeBottomDivider = self:scalePixelToScreenHeight(9)
    local gapBeforeFooter = self:scalePixelToScreenHeight(7)
    local closeGlyphHeight = self:scalePixelToScreenHeight(16)
    local padBottom = self:scalePixelToScreenHeight(9)

    local titleLines = {}
    if formattedTitle ~= nil and formattedTitle ~= "" then
        titleLines = self:wrapText(formattedTitle, fullTextWidth, titleTextSize)
    end
    local hasTitle = #titleLines > 0

    local lines = self:wrapText(rawText, fullTextWidth, textSize)

    local dynamicHeight = 0
    if hasTitle then
        dynamicHeight = padTop + (#titleLines * titleLineHeight) + gapAfterTitle + titleDividerHeight + gapAfterTopDivider + (#lines * lineHeight) + gapBeforeBottomDivider +
            titleDividerHeight + gapBeforeFooter + closeGlyphHeight + padBottom
    else
        dynamicHeight = padTop + (#lines * lineHeight) + gapBeforeFooter + closeGlyphHeight + padBottom
    end

    local baseAnchorY = 0.14 -- Sitting comfortably in lower screen region
    local panelX = (1.0 - panelWidth) * 0.5
    local panelY = baseAnchorY

    self.activeNotification = {
        title = formattedTitle,
        text = rawText,
        titleLines = titleLines,
        lines = lines,
        hasTitle = hasTitle,
        panelX = panelX,
        panelY = panelY,
        panelWidth = panelWidth,
        dynamicHeight = dynamicHeight,
        padding = padding,
        titleTextSize = titleTextSize,
        titleLineHeight = titleLineHeight,
        textSize = textSize,
        lineHeight = lineHeight,
        padTop = padTop,
        gapAfterTitle = gapAfterTitle,
        titleDividerHeight = titleDividerHeight,
        gapAfterTopDivider = gapAfterTopDivider,
        gapBeforeBottomDivider = gapBeforeBottomDivider,
        gapBeforeFooter = gapBeforeFooter,
        closeGlyphHeight = closeGlyphHeight,
        padBottom = padBottom,
        durationMs = displayDuration,
        isPersistent = isPersistent,
        timer = 0,
        isTutorial = isTutorial or false,
        tutorialKey = tutorialKey
    }

    if tutorialKey then
        self.seenTutorials[tutorialKey] = true
        if RHM_NotificationManager.seenTutorials then
            RHM_NotificationManager.seenTutorials[tutorialKey] = true
        end
        self.cooldownTimer = self.cooldownDurationMs
        if self.settings and self.settings.save then
            self.settings:save()
        end
    end

    rhm_log(string.format("RHM [NotificationManager]: Displaying '%s' (tutorialKey=%s, duration=%dms)", tostring(formattedTitle), tostring(tutorialKey), displayDuration))
end

function RHM_NotificationManager:dismissNotification()
    self.activeNotification = nil
end

function RHM_NotificationManager:closeActiveNotification()
    self:dismissNotification()
end

---EN: Displays an optically centered moisture probe result popup that auto-fades cleanly
---UA: Відображає оптично центроване спливаюче вікно результату вимірювання вологоміра з автозникненням
function RHM_NotificationManager:showProbeReport(reading, durationMs)
    if reading == nil then
        return
    end

    local isValid = (reading.valid == true)
    local isSoil = (reading.mode == "soil")
    local isSoilTool = ((reading.instrumentMode or reading.mode) == "soil")
    local function buildProbePageData(pageReading, persistentFlag, pageDuration)
        local pIsSoil = (pageReading.mode == "soil")
        local pIsSoilTool = (pageReading.instrumentMode == "soil") or pIsSoil
        local pIsValid = (pageReading.valid == true)
        local pPrimary = pageReading.primaryPct or 0.0
        local pLimit = pageReading.limitPct or 14.5
        local pMinDry = pageReading.minDryPct or 0.0
        local pTrend = pageReading.trendPerHour or 0.0
        local pDrag = pageReading.dragPct or 0.0
        local pSign = (pTrend >= 0) and "+" or ""
        local pLimitTrend = (pMinDry > 0.0)
            and string.format("%.1f–%.1f%% (%s%.1f%%/h)", pMinDry, pLimit, pSign, pTrend)
            or string.format("<= %.1f%%  (%s%.1f%%/h)", pLimit, pSign, pTrend)
        local pLimitOnly = (pMinDry > 0.0)
            and string.format("%.1f–%.1f%%", pMinDry, pLimit)
            or string.format("%.1f%%", pLimit)

        local pInstrument = pIsSoilTool
            and getProbeL10n("rhm_probe_hud_soil_title", "RHM TERRAPROBE S1")
            or getProbeL10n("rhm_probe_hud_grain_title", "RHM PROGRAIN M1")
        local pSource = tostring(pageReading.sourceTag or "")
        if pSource == "" then
            pSource = pIsSoil
                and getProbeL10n("rhm_probe_badge_soil", "SOIL")
                or getProbeL10n("rhm_probe_badge_grain", "GRAIN")
        end

        local pHasQ = (pageReading.hasQuality == true)
        local pGrade = math.max(1, math.min(4, math.floor(tonumber(pageReading.grainGrade) or 2)))
        local pMod = math.floor((tonumber(pageReading.qualityPriceMod) or 0.0) * 100.0 + ((tonumber(pageReading.qualityPriceMod) or 0.0) >= 0 and 0.5 or -0.5))
        local pModSign = (pMod > 0) and "+" or ""
        local pGradeStr, pImpLabel, pCrkLabel, pImpStr, pCrkStr = "", "", "", "", ""
        if pHasQ then
            local rhmSets = g_realisticHarvestManager and g_realisticHarvestManager.settings
            local qModeP = (rhmSets and rhmSets.grainQualityMode) or 3
            local classText = getProbeL10n("rhm_quality_class_" .. tostring(pGrade), "Class " .. tostring(pGrade))
            if qModeP == 3 then
                pGradeStr = string.format("%s (%s%d%%)", classText, pModSign, pMod)
            else
                pGradeStr = classText
            end
            if RHM_GrainQualityManager ~= nil and RHM_GrainQualityManager.getQualityLabels ~= nil then
                pImpLabel, pCrkLabel = RHM_GrainQualityManager.getQualityLabels(pageReading.qualityMachineType)
            elseif pageReading.qualityMachineType == "root" then
                pImpLabel = getProbeL10n("rhm_quality_dirt_short", "Dirt Tare")
                pCrkLabel = getProbeL10n("rhm_quality_bruise_short", "Bruised")
            elseif pageReading.qualityMachineType == "specialty" then
                pImpLabel = getProbeL10n("rhm_quality_leaves_short", "Leaves")
                pCrkLabel = getProbeL10n("rhm_quality_bruise_short", "Bruised")
            else
                pImpLabel = getProbeL10n("rhm_quality_impurity_short", "Trash")
                pCrkLabel = getProbeL10n("rhm_quality_cracked_short", "Cracked")
            end
            pImpStr = string.format("%.1f%%", pageReading.impurityPct or 0.0)
            pCrkStr = string.format("%.1f%%", pageReading.crackedPct or 0.0)
        end

        return {
            isProbeReport = true,
            isPersistent = (persistentFlag == true),
            durationMs = pageDuration,
            timer = 0,
            mode = pIsSoil and "soil" or "grain",
            isSoil = pIsSoil,
            isSoilTool = pIsSoilTool,
            isContainer = (pageReading.isContainer == true),
            hasQuality = pHasQ,
            grainGrade = pGrade,
            gradeStr = pGradeStr,
            lblGrade = getProbeL10n("rhm_probe_lbl_grade", "Quality Grade"),
            impLabel = pImpLabel,
            crkLabel = pCrkLabel,
            impStr = pImpStr,
            crkStr = pCrkStr,
            valid = pIsValid,
            instrumentTitle = pInstrument,
            sourceTag = pSource,
            targetTitle = tostring(pageReading.title or ""),
            primaryLabel = tostring(pageReading.primaryLabel or "GRAIN MOISTURE"),
            primaryPct = pPrimary,
            limitPct = pLimit,
            minDryPct = pMinDry,
            heroStr = string.format("%.1f%%", pPrimary),
            limitAndTrend = pLimitTrend,
            limitOnlyStr = pLimitOnly,
            strawText = tostring(pageReading.strawText or "--"),
            dragPct = pDrag,
            dragStr = string.format("+%.0f%%", pDrag),
            microText = tostring(pageReading.microText or "--"),
            forecastText = tostring(pageReading.forecastText or ""),
            adviceText = tostring(pageReading.adviceText or ""),
            statusBadge = tostring(pageReading.statusBadge or ""),
            severity = pageReading.severity or 0,
            lblLocation = getProbeL10n("rhm_probe_lbl_location", "Location"),
            lblCrop = getProbeL10n("rhm_probe_lbl_crop", "Crop"),
            lblSafeLimit = (pMinDry > 0.0)
                and getProbeL10n("rhm_probe_lbl_range", "Safe")
                or getProbeL10n("rhm_probe_lbl_limit", "Safe <="),
            lblLimitTrend = getProbeL10n("rhm_probe_lbl_limit_trend", "Safe / Trend"),
            lblDrag = getProbeL10n("rhm_probe_lbl_drag", "Root Share Drag"),
            lblDew = getProbeL10n("rhm_probe_lbl_dew", "Straw / Dew"),
            lblMicro = getProbeL10n("rhm_probe_lbl_micro", "Microclimate"),
            lblWindow = getProbeL10n("rhm_probe_lbl_window", "Drying Window"),
        }
    end

    local parsedDuration = tonumber(durationMs)
    local isPersistent = (reading.isPersistent == true) or (parsedDuration ~= nil and parsedDuration <= 0)
    local displayDuration = isPersistent and 60000 or math.max(1500, parsedDuration or (isValid and 8000 or 4500))

    if type(reading.siloPages) == "table" and #reading.siloPages > 0 then
        local pages = {}
        for i = 1, #reading.siloPages do
            pages[i] = buildProbePageData(reading.siloPages[i], true, 60000)
        end
        local pageIdx = math.max(1, math.min(#pages, math.floor(tonumber(reading.siloPageIdx) or 1)))
        local active = {}
        for k, v in pairs(pages[pageIdx]) do
            active[k] = v
        end
        active.pages = pages
        active.pageIndex = pageIdx
        active.pageCount = #pages
        active.isPersistent = true
        active.durationMs = 60000
        active.timer = 0
        self.activeNotification = active
        rhm_log(string.format("RHM [NotificationManager]: Displaying persistent silo probe report (%d pages)", #pages))
    else
        local single = buildProbePageData(reading, isPersistent, displayDuration)
        single.pageIndex = 1
        single.pageCount = 1
        self.activeNotification = single
        rhm_log(string.format("RHM [NotificationManager]: Displaying probe report (mode=%s, valid=%s, persistent=%s, duration=%dms)",
            tostring(reading.mode), tostring(isValid), tostring(isPersistent), displayDuration))
    end
end

function RHM_NotificationManager:stepProbePage(delta)
    local n = self.activeNotification
    if not (n and n.isProbeReport == true and n.pages ~= nil and (n.pageCount or 0) > 1) then
        return false
    end
    local nextIdx = ((n.pageIndex - 1 + delta) % n.pageCount) + 1
    local src = n.pages[nextIdx]
    if src == nil then
        return false
    end
    for k, v in pairs(src) do
        n[k] = v
    end
    n.pageIndex = nextIdx
    n.isPersistent = true
    n.timer = math.max(n.timer or 0, 200)
    return true
end

---EN: Dismisses the current notification only if it is an active moisture probe report
function RHM_NotificationManager:dismissProbeReport()
    if self.activeNotification ~= nil and self.activeNotification.isProbeReport == true then
        self:dismissNotification()
    end
end

---EN: Draws authentic FS25 9-slice rounded translucent panel
---UA: Малює автентичну 9-секційну заокруглену напівпрозору панель FS25
function RHM_NotificationManager:drawPanelBackground(x, y, w, h, color)
    if not self.roundedOverlay or not self.roundedUVs then return end

    local c = color or COLOR_BG
    local r = c[1] or 0.0
    local g = c[2] or 0.0
    local b = c[3] or 0.0
    local a = c[4] or 0.72

    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local snappedX = math.floor(x * screenW + 0.5) / screenW
    local snappedY = math.floor(y * screenH + 0.5) / screenH
    local snappedW = math.max(math.floor(w * screenW + 0.5) / screenW, 1 / screenW)
    local snappedH = math.max(math.floor(h * screenH + 0.5) / screenH, 1 / screenH)

    local cornerW = math.min(math.floor((6 / screenW) * screenW + 0.5) / screenW, snappedW * 0.5)
    local cornerH = math.min(math.floor((6 / screenH) * screenH + 0.5) / screenH, snappedH * 0.5)

    local leftX = snappedX
    local centerX = snappedX + cornerW
    local rightX = snappedX + snappedW - cornerW
    local bottomY = snappedY
    local centerY = snappedY + cornerH
    local topY = snappedY + snappedH - cornerH
    local centerW = math.max(rightX - centerX, 0)
    local centerH = math.max(topY - centerY, 0)

    local overlay = self.roundedOverlay
    overlay:setColor(r, g, b, a)

    local function renderSlice(sx, sy, sw, sh, uvs)
        if sw <= 0 or sh <= 0 or not uvs then return end
        overlay:setPosition(sx, sy)
        overlay:setDimension(sw, sh)
        overlay:setUVs(uvs)
        overlay:render()
    end

    local uvs = self.roundedUVs
    renderSlice(leftX, bottomY, cornerW, cornerH, uvs.bottomLeft)
    renderSlice(centerX, bottomY, centerW, cornerH, uvs.bottom)
    renderSlice(rightX, bottomY, cornerW, cornerH, uvs.bottomRight)

    renderSlice(leftX, centerY, cornerW, centerH, uvs.left)
    renderSlice(centerX, centerY, centerW, centerH, uvs.center)
    renderSlice(rightX, centerY, cornerW, centerH, uvs.right)

    renderSlice(leftX, topY, cornerW, cornerH, uvs.topLeft)
    renderSlice(centerX, topY, centerW, cornerH, uvs.top)
    renderSlice(rightX, topY, cornerW, cornerH, uvs.topRight)
end

---EN: Draws a solid rectangle using atlas white pixel
---UA: Малює суцільний прямокутник за допомогою білого пікселя з атласу
function RHM_NotificationManager:drawRect(x, y, w, h, r, g, b, a)
    if not self.rectOverlay then return end
    self.rectOverlay:setPosition(x, y)
    self.rectOverlay:setDimension(w, h)
    self.rectOverlay:setColor(r, g, b, a or 1.0)
    self.rectOverlay:render()
end

---EN: Draws a bordered rectangle (e.g. for button pills)
---UA: Малює прямокутник з рамкою (наприклад, для кнопок-підказок)
function RHM_NotificationManager:drawBorderedRect(x, y, w, h, bgR, bgG, bgB, bgA, borderR, borderG, borderB, borderA, borderWidth)
    local bw = borderWidth or (1 / (g_screenWidth or 1920))
    local bh = borderWidth or (1 / (g_screenHeight or 1080))
    self:drawRect(x, y, w, h, bgR, bgG, bgB, bgA)
    self:drawRect(x, y + h - bh, w, bh, borderR, borderG, borderB, borderA)
    self:drawRect(x, y, w, bh, borderR, borderG, borderB, borderA)
    self:drawRect(x, y + bh, bw, h - bh * 2, borderR, borderG, borderB, borderA)
    self:drawRect(x + w - bw, y + bh, bw, h - bh * 2, borderR, borderG, borderB, borderA)
end

---EN: Gets or caches the close glyph element (avoids recreating every frame)
function RHM_NotificationManager:getNotificationCloseGlyph(glyphWidth, glyphHeight)
    if g_inputDisplayManager == nil or InputGlyphElement == nil or InputAction == nil then
        return nil
    end

    local closeAction = InputAction.RHM_CLOSE_NOTIFICATION or InputAction.MENU_ACCEPT or InputAction.ACTIVATE_OBJECT

    if self.notificationCloseGlyph == nil then
        self.notificationCloseGlyph = InputGlyphElement.new(g_inputDisplayManager, glyphWidth, glyphHeight)
        self.notificationCloseGlyph:setKeyboardGlyphColor(COLOR_ACCENT, {0.0, 0.0, 0.0, 0.72})
        self.notificationCloseGlyph:setButtonGlyphColor(COLOR_ACCENT)
        self.notificationCloseGlyphWidth = glyphWidth
        self.notificationCloseGlyphHeight = glyphHeight
    elseif self.notificationCloseGlyphWidth ~= glyphWidth or self.notificationCloseGlyphHeight ~= glyphHeight then
        self.notificationCloseGlyph:delete()
        self.notificationCloseGlyph = InputGlyphElement.new(g_inputDisplayManager, glyphWidth, glyphHeight)
        self.notificationCloseGlyph:setKeyboardGlyphColor(COLOR_ACCENT, {0.0, 0.0, 0.0, 0.72})
        self.notificationCloseGlyph:setButtonGlyphColor(COLOR_ACCENT)
        self.notificationCloseGlyphWidth = glyphWidth
        self.notificationCloseGlyphHeight = glyphHeight
        self.notificationCloseGlyphInputMode = nil
    end

    local inputMode = g_inputBinding ~= nil and g_inputBinding:getInputHelpMode() or nil
    if self.notificationCloseGlyphInputMode ~= inputMode then
        self.notificationCloseGlyph:setAction(closeAction, nil, nil, true)
        self.notificationCloseGlyphInputMode = inputMode
    end

    return self.notificationCloseGlyph
end

---EN: Gets or caches the Enter/Gamepad-A close glyph for probe result popups (avoids LMB confusion with scan trigger)
function RHM_NotificationManager:getProbeCloseGlyph(glyphWidth, glyphHeight)
    if g_inputDisplayManager == nil or InputGlyphElement == nil or InputAction == nil then
        return nil
    end

    local closeAction = InputAction.MENU_ACCEPT or InputAction.ACTIVATE_OBJECT

    if self.probeCloseGlyph == nil then
        self.probeCloseGlyph = InputGlyphElement.new(g_inputDisplayManager, glyphWidth, glyphHeight)
        self.probeCloseGlyph:setKeyboardGlyphColor(COLOR_ACCENT, {0.0, 0.0, 0.0, 0.72})
        self.probeCloseGlyph:setButtonGlyphColor(COLOR_ACCENT)
        self.probeCloseGlyphWidth = glyphWidth
        self.probeCloseGlyphHeight = glyphHeight
    elseif self.probeCloseGlyphWidth ~= glyphWidth or self.probeCloseGlyphHeight ~= glyphHeight then
        self.probeCloseGlyph:delete()
        self.probeCloseGlyph = InputGlyphElement.new(g_inputDisplayManager, glyphWidth, glyphHeight)
        self.probeCloseGlyph:setKeyboardGlyphColor(COLOR_ACCENT, {0.0, 0.0, 0.0, 0.72})
        self.probeCloseGlyph:setButtonGlyphColor(COLOR_ACCENT)
        self.probeCloseGlyphWidth = glyphWidth
        self.probeCloseGlyphHeight = glyphHeight
        self.probeCloseGlyphInputMode = nil
    end

    local inputMode = g_inputBinding ~= nil and g_inputBinding:getInputHelpMode() or nil
    if self.probeCloseGlyphInputMode ~= inputMode then
        self.probeCloseGlyph:setAction(closeAction, nil, nil, true)
        self.probeCloseGlyphInputMode = inputMode
    end

    return self.probeCloseGlyph
end

function RHM_NotificationManager:getNotificationGamepadState()
    if getNumOfGamepads == nil or getInputButton == nil then
        return false
    end

    local numGamepads = getNumOfGamepads()
    for gamepadId = 0, numGamepads - 1 do
        if getInputButton(1, gamepadId) > 0 then
            return true
        end
    end
    return false
end

function RHM_NotificationManager:updateInput()
    if not self.activeNotification then return end

    local isGamepadDown = self:getNotificationGamepadState()

    if isGamepadDown and not self.gamepadButtonDownLast then
        self:dismissNotification()
        self.gamepadButtonDownLast = true
        return
    end

    self.gamepadButtonDownLast = isGamepadDown
end

---EN: Helper to detect if a combine cutter is currently active (lowered and spinning)
function RHM_NotificationManager.getIsCutterActive(combineVehicle)
    if not combineVehicle then return false end

    if rhm_Combine and rhm_Combine.getIsCutterWorking then
        return rhm_Combine.getIsCutterWorking(combineVehicle)
    end

    local spec_combine = combineVehicle.spec_combine
    if spec_combine and spec_combine.attachedCutters then
        for cutter, _ in pairs(spec_combine.attachedCutters) do
            if cutter.spec_cutter then
                local isLowered = (cutter.getIsLowered and cutter:getIsLowered(false))
                if cutter:getIsTurnedOn() and isLowered then
                    return true
                end
            end
        end
    end

    if combineVehicle.spec_cutter then
        local isLowered = (combineVehicle.getIsLowered and combineVehicle:getIsLowered(false))
        if combineVehicle:getIsTurnedOn() and isLowered then
            return true
        end
    end

    return false
end

---EN: Main update tick for managing timer and cascading onboarding tutorials
function RHM_NotificationManager:update(dt, combineVehicle)
    -- Poll gamepad dismiss
    self:updateInput()

    -- 1. Advance active notification timer
    if self.activeNotification then
        self.activeNotification.timer = self.activeNotification.timer + dt
        if not self.activeNotification.isPersistent and self.activeNotification.timer >= self.activeNotification.durationMs then
            self:dismissNotification()
        end
        return
    end

    -- 2. Respect settings toggle
    if self.settings and self.settings.getEnableTutorials and not self.settings:getEnableTutorials() then
        return
    end

    -- 3. Decrement cooldown between tutorial hints
    if self.cooldownTimer > 0 then
        self.cooldownTimer = self.cooldownTimer - dt
        return
    end

    -- 4. Only evaluate triggers if player is controlling an active combine
    if not combineVehicle then return end
    local spec = combineVehicle.spec_rhm_Combine
    if not spec or not spec.data then
        return
    end

    local isCutterActive = RHM_NotificationManager.getIsCutterActive(combineVehicle)
    local speed = (combineVehicle.getLastSpeed and combineVehicle:getLastSpeed()) or 0
    local isHarvesting = isCutterActive and speed > 0.5
    local load = (spec.data and spec.data.load) or 0
    local cropLoss = (spec.data and spec.data.cropLoss) or 0
    local moisture = (spec.data and spec.data.moisture) or 0

    if isHarvesting then
        self.harvestActiveRunTime = self.harvestActiveRunTime + dt
        if spec.packageLevel == 1 then
            self.cumulativeTier1HarvestTime = self.cumulativeTier1HarvestTime + dt
        end
    else
        self.harvestActiveRunTime = math.max(0, self.harvestActiveRunTime - dt * 0.5)
    end

    -- =========================================================================
    -- CASCADING TUTORIAL TRIGGERS (Priority order, max 1 trigger per check)
    -- =========================================================================

    -- TRIGGER 1: First Harvest / Welcome (triggers upon boarding combine)
    if not self.seenTutorials["WELCOME"] then
        local title = "REALISTIC HARVESTING"
        local msg = g_i18n:hasText("rhm_tut_welcome_msg") and g_i18n:getText("rhm_tut_welcome_msg") or
            "Harvesting speed is now dynamically controlled by crop density, engine power, and moisture. Press Right Shift + K to open " .. "the combine calibration terminal."
        self:showNotification(title, msg, 0, true, "WELCOME")
        return
    end

    -- TRIGGER 1B: External Environmental Moisture Mod Detected while Built-in Mode is Active
    if not self.seenTutorials["EXT_MOISTURE_DETECTED"]
        and RHM_MoistureAdapter ~= nil
        and RHM_MoistureAdapter.getMoistureSourceMode ~= nil
        and RHM_MoistureAdapter.getMoistureSourceMode() == 1
        and RHM_MoistureAdapter.getProvider ~= nil
        and RHM_MoistureAdapter.getProvider() ~= nil then
        local title = (g_i18n and g_i18n:hasText("rhm_tut_ext_moisture_title")) and g_i18n:getText("rhm_tut_ext_moisture_title") or "EXTERNAL MOISTURE MOD DETECTED"
        local msg = (g_i18n and g_i18n:hasText("rhm_tut_ext_moisture_msg")) and g_i18n:getText("rhm_tut_ext_moisture_msg") or
            ("An external moisture mod is active in this savegame. Realistic Harvesting uses its own built-in moisture engine by default; "
            .. "to synchronize grain moisture readings with your external mod, switch Moisture Source to 'External Sync' in Game Settings.")
        self:showNotification(title, msg, 0, true, "EXT_MOISTURE_DETECTED")
        return
    end

    local isArcadeMotor = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.difficultyMotor == 1)
    local isArcadeLoss = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.difficultyLoss == 1)

    -- TRIGGER 2: Crop Settings Calibration Check (after 3.5s steady harvesting on active crop)
    local memory = spec.combineMemory
    local cropName = (memory and memory.currentCrop) or (spec.loadCalculator and spec.loadCalculator.currentCrop)
    if isHarvesting and self.harvestActiveRunTime >= 3500 and cropName and cropName ~= "" and cropName ~= "UNKNOWN" then
        local calTutKey = "CALIB_" .. tostring(cropName)
        if not self.seenTutorials[calTutKey] and memory then
            local _, _, warnings = memory:checkSettingsForCrop(cropName, nil, true)
            local isCalibrated = memory.calibratedCrops and memory.calibratedCrops[cropName]
            local cropTitle = (RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase:getCropTitle(cropName)) or cropName

            if (warnings and #warnings > 0) or not isCalibrated then
                local title = g_i18n:hasText("rhm_tut_calib_warn_title") and g_i18n:getText("rhm_tut_calib_warn_title") or "COMBINE CALIBRATION"
                local msg
                if warnings and #warnings > 0 then
                    local badParams = {}
                    local mTypeWarn = (spec and spec.machineType) or (spec and spec.combineMemory and spec.combineMemory.machineType) or "grain"
                    for _, w in ipairs(warnings) do
                        local pLabel = nil
                        if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getParamLabel then
                            pLabel = RHM_CombineSettingsDatabase:getParamLabel(mTypeWarn, w.param)
                        end
                        if not pLabel or pLabel == "" then
                            local pKey = "rhm_ui_" .. tostring(w.param)
                            if w.param == "concave" or w.param == "feeder" then pKey = "rhm_ui_feeder_speed"
                            elseif w.param == "rotor" then pKey = "rhm_ui_rotor_speed"
                            elseif w.param == "fan" then pKey = "rhm_ui_fan_speed"
                            elseif w.param == "upperSieve" then pKey = "rhm_ui_upper_sieve"
                            elseif w.param == "lowerSieve" then pKey = "rhm_ui_lower_sieve"
                            end
                            pLabel = (g_i18n:hasText(pKey) and g_i18n:getText(pKey)) or w.param
                        end
                        table.insert(badParams, pLabel)
                        if #badParams >= 2 then break end
                    end
                    local paramStr = table.concat(badParams, ", ")
                    local template = g_i18n:hasText("rhm_tut_calib_warn_params_msg") and g_i18n:getText("rhm_tut_calib_warn_params_msg") or
                        "Suboptimal settings detected for %s (%s out of tolerance)! Operating with misaligned components causes high power " ..
                        "drag and crop losses. Press Right Shift + K to calibrate."
                    msg = string.format(template, cropTitle, paramStr)
                else
                    local template = g_i18n:hasText("rhm_tut_calib_warn_msg") and g_i18n:getText("rhm_tut_calib_warn_msg") or
                        "The combine is not yet calibrated for %s! Operating with unadjusted clearance, rotor speed, or sieves causes extra " ..
                        "engine load and severe grain losses. Press Right Shift + K to adjust your settings."
                    msg = string.format(template, cropTitle)
                end
                self:showNotification(title, msg, 0, true, calTutKey)
                return
            else
                local title = g_i18n:hasText("rhm_tut_calib_ok_title") and g_i18n:getText("rhm_tut_calib_ok_title") or "OPTIMAL CALIBRATION VERIFIED"
                local template = g_i18n:hasText("rhm_tut_calib_ok_msg") and g_i18n:getText("rhm_tut_calib_ok_msg") or
                    "All combine threshing and cleaning mechanisms are calibrated within optimal tolerance for %s. Operating at maximum " .. "efficiency!"
                local msg = string.format(template, cropTitle)
                self:showNotification(title, msg, 6000, true, calTutKey)
                return
            end
        end
    end

    -- TRIGGER 3: Engine Overload (> 98%)
    if not isArcadeMotor and not self.seenTutorials["OVERLOAD"] and isHarvesting and load >= 98 then
        local title = g_i18n:hasText("rhm_tut_overload_title") and g_i18n:getText("rhm_tut_overload_title") or "ENGINE OVERLOAD"
        local msg = g_i18n:hasText("rhm_tut_overload_msg") and g_i18n:getText("rhm_tut_overload_msg") or
            "The combine is operating at peak capacity! The hydrostatic drive automatically slows down to protect the drum. In " ..
            "extreme overloads, the threshing unit may clog."
        self:showNotification(title, msg, 0, true, "OVERLOAD")
        return
    end

    -- TRIGGER 4: Excessive Crop Loss (> 1.5%)
    if not isArcadeLoss and not self.seenTutorials["LOSS"] and isHarvesting and cropLoss > 1.5 then
        local title = g_i18n:hasText("rhm_tut_loss_title") and g_i18n:getText("rhm_tut_loss_title") or "CROP LOSS"
        local msg = g_i18n:hasText("rhm_tut_loss_msg") and g_i18n:getText("rhm_tut_loss_msg") or
            "Excessive crop loss detected! Rotor speed, fan airflow, or sieve openings are misaligned for this crop. Press " .. "Right Shift + K to adjust your calibration settings."
        self:showNotification(title, msg, 0, true, "LOSS")
        return
    end

    -- TRIGGER 5: High Moisture / Muddy Soil (respects per-crop limits and enableMoisture)
    local isMoistureEnabled = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false)
    local weather = g_currentMission and g_currentMission.environment and g_currentMission.environment.weather
    local isRaining = weather and weather.getIsRaining
        and (not RHM_MoistureSystem or not RHM_MoistureSystem.isNativeWeatherReady or RHM_MoistureSystem.isNativeWeatherReady(weather))
        and weather:getIsRaining() or false
    local mType = spec.machineType or (spec.combineMemory and spec.combineMemory.machineType) or "grain"
    if isMoistureEnabled and mType ~= "forage" and mType ~= "cotton" and not self.seenTutorials["MOISTURE"] and isHarvesting then
        local mLimit = (spec.data and spec.data.moistureLimit) or 14.5
        local mMode = (spec.data and spec.data.moistureMode) or ((mType == "root") and "soil" or "grain")
        local strawRatio = (spec.data and spec.data.strawWetnessRatio) or 0.0
        local isHighMoisture = false
        if mMode == "soil" then
            isHighMoisture = (moisture > (mLimit + 1.5))
        else
            isHighMoisture = (moisture > (mLimit + 0.5)) or (strawRatio > 0.55) or isRaining
        end
        if isHighMoisture then
            local title = g_i18n:hasText("rhm_tut_moisture_title") and g_i18n:getText("rhm_tut_moisture_title") or "HIGH MOISTURE"
            local msg = g_i18n:hasText("rhm_tut_moisture_msg") and g_i18n:getText("rhm_tut_moisture_msg") or
                "Damp straw and grain require significantly more horsepower to thresh, reducing your harvesting speed and increasing " ..
                "loss risk. Harvest during dry conditions for optimal efficiency."
            self:showNotification(title, msg, 0, true, "MOISTURE")
            return
        end
    end

    -- TRIGGER 6: Weed Resistance (dense weed biomass >= 20%)
    local isWeedEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWeedLoad ~= false)
    local weedRatio = (spec.data and spec.data.weedRatio) or (spec.loadCalculator and spec.loadCalculator.currentWeedRatio) or 0
    if not isArcadeMotor and not self.seenTutorials["WEED_LOAD"] and isHarvesting and isWeedEnabled and weedRatio >= 0.20 then
        local title = g_i18n:hasText("rhm_tut_weed_title") and g_i18n:getText("rhm_tut_weed_title") or "WEED RESISTANCE"
        local msg = g_i18n:hasText("rhm_tut_weed_msg") and g_i18n:getText("rhm_tut_weed_msg") or
            "Dense green weed patches under the cutterbar significantly increase cutting resistance and drum drag (+15-25% " ..
            "load). The speed controller slows down automatically to prevent intake clogging."
        self:showNotification(title, msg, 0, true, "WEED_LOAD")
        return
    end

    -- TRIGGER 7: Slope Losses (> 7 deg lateral tilt)
    local isSlopeEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableSlopeLoss ~= false)
    local slopeAngle = spec.data.slopeAngle or (spec.loadCalculator and spec.loadCalculator.smoothedSlopeAngle) or 0
    if not isArcadeLoss and not self.seenTutorials["SLOPE_LOSS"] and isHarvesting and isSlopeEnabled and slopeAngle >= 7.0 then
        local title = g_i18n:hasText("rhm_tut_slope_title") and g_i18n:getText("rhm_tut_slope_title") or "SLOPE CROP LOSS"
        local msg = g_i18n:hasText("rhm_tut_slope_msg") and g_i18n:getText("rhm_tut_slope_msg") or
            "Operating on hillside slopes tilts the cleaning shoe, causing grain to pool on one side of the chaffer and cascade " ..
            "out with the chaff. Reduce ground speed on cross-slopes to minimize losses."
        self:showNotification(title, msg, 0, true, "SLOPE_LOSS")
        return
    end

    -- TRIGGER 8: Cutter & Knife Wear (wear loss >= 0.6% or cutter damage >= 40%)
    local isWearEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWearLoss ~= false)
    local wearLoss = spec.data.wearLoss or (spec.loadCalculator and spec.loadCalculator.wearLoss) or 0
    local cutterDamage = 0
    if combineVehicle.getAttachedImplements then
        for _, impl in pairs(combineVehicle:getAttachedImplements()) do
            if impl.object and impl.object.getDamageAmount then
                cutterDamage = math.max(cutterDamage, impl.object:getDamageAmount())
            end
        end
    end
    if not isArcadeLoss and not self.seenTutorials["WEAR_LOSS"] and isHarvesting and isWearEnabled and (wearLoss >= 0.6 or cutterDamage >= 0.40) then
        local title = g_i18n:hasText("rhm_tut_wear_title") and g_i18n:getText("rhm_tut_wear_title") or "CUTTER & KNIFE WEAR"
        local msg = g_i18n:hasText("rhm_tut_wear_msg") and g_i18n:getText("rhm_tut_wear_msg") or
            "Worn cutterbar knife sections and dull threshing elements increase intake drag and cause grain shattering losses at " ..
            "the header. Service your machinery at the workshop to restore peak performance."
        self:showNotification(title, msg, 0, true, "WEAR_LOSS")
        return
    end

    -- TRIGGER 9: Headland Turn Speed Memory (cutter raised after >= 8s harvest)
    if not self.seenTutorials["HEADLAND"] and not isCutterActive and self.harvestActiveRunTime >= 8000 then
        local title = g_i18n:hasText("rhm_tut_headland_title") and g_i18n:getText("rhm_tut_headland_title") or "WORKING SPEED MEMORY"
        local msg = g_i18n:hasText("rhm_tut_headland_msg") and g_i18n:getText("rhm_tut_headland_msg") or
            "The combine automatically remembers your cruising harvest speed across field turns. When lowering the header for " ..
            "the next row, it will smoothly accelerate back to this speed."
        self:showNotification(title, msg, 0, true, "HEADLAND")
        return
    end

    -- TRIGGER 10: Upgrade Tiers (2 cumulative minutes on Tier 1 combine)
    if not self.seenTutorials["UPGRADE_TIERS"] and spec.packageLevel == 1 and self.cumulativeTier1HarvestTime >= 120000 then
        local title = g_i18n:hasText("rhm_tut_upgrade_title") and g_i18n:getText("rhm_tut_upgrade_title") or "UPGRADE PACKAGES"
        local msg = g_i18n:hasText("rhm_tut_upgrade_msg") and g_i18n:getText("rhm_tut_upgrade_msg") or
            "Harvester upgrade packages are available at the vehicle shop: Tier 2 (Loss Sensors), Tier 3 (Yield & Moisture " ..
            "Telemetry), and Tier 4 (Auto-Optimize Pro)."
        self:showNotification(title, msg, 0, true, "UPGRADE_TIERS")
        return
    end

    -- TRIGGER 11: Interactive HUD Drag & Docking (after active harvesting run time >= 25s)
    if not self.seenTutorials["HUD_DRAG"] and self.harvestActiveRunTime >= 25000 then
        local title = g_i18n:hasText("rhm_tut_hud_drag_title") and g_i18n:getText("rhm_tut_hud_drag_title") or "INTERACTIVE HUD"
        local msg = g_i18n:hasText("rhm_tut_hud_drag_msg") and g_i18n:getText("rhm_tut_hud_drag_msg") or
            "Press Middle Mouse Button (MMB) to unlock the cursor, then hold Left Mouse Button (LMB) to drag the HUD or snap it " .. "beneath the F1 menu and screen edges."
        self:showNotification(title, msg, 0, true, "HUD_DRAG")
        return
    end

    -- TRIGGER 12: Field Job Counter & Quick Reset (accumulated area >= 0.15 ha)
    local tripArea = (spec.trip and spec.trip.harvestedAreaHa) or 0
    if not self.seenTutorials["TRIP_COUNTER"] and tripArea >= 0.15 then
        local title = g_i18n:hasText("rhm_tut_trip_title") and g_i18n:getText("rhm_tut_trip_title") or "FIELD JOB COUNTER"
        local msg = g_i18n:hasText("rhm_tut_trip_msg") and g_i18n:getText("rhm_tut_trip_msg") or
            "Press Right Shift + J to view your field yield summary, financial loss analysis, and fleet status. To quickly reset the " ..
            "counter for a new field, hold Right Shift + R for 1 second in the cab!"
        self:showNotification(title, msg, 0, true, "TRIP_COUNTER")
        return
    end

    -- TRIGGER 13: Straw Chopper Power Consumption (straw chopper active + high load >= 85%)
    local isChopperActive = (spec.data and spec.data.isStrawChopperActive) or (spec.loadCalculator and spec.loadCalculator.isStrawChopperActive) or false
    if not self.seenTutorials["STRAW_CHOPPER"] and isHarvesting and isChopperActive and load >= 85 then
        local title = g_i18n:hasText("rhm_tut_chopper_title") and g_i18n:getText("rhm_tut_chopper_title") or "STRAW CHOPPER POWER"
        local msg = g_i18n:hasText("rhm_tut_chopper_msg") and g_i18n:getText("rhm_tut_chopper_msg") or
            "Chopping straw consumes an extra 15-20% of engine power compared to swathing. If you need more harvesting speed on " .. "dense crops, switch to laying a swath."
        self:showNotification(title, msg, 0, true, "STRAW_CHOPPER")
        return
    end

    -- TRIGGER 14: Clogging & Feeder Slip Clutch Onboarding
    local clogState = (spec.data and spec.data.clogState) or 0
    if not self.seenTutorials["CLOGGING_INTRO"] and clogState >= 2 then
        local title = (g_i18n and g_i18n:hasText("rhm_tut_clog_title")) and g_i18n:getText("rhm_tut_clog_title") or "FEEDER CLOGGING"
        local msg = (g_i18n and g_i18n:hasText("rhm_tut_clog_msg")) and g_i18n:getText("rhm_tut_clog_msg") or
            "Prolonged overload or wet/weedy crops can trigger the slip clutch or jam the feeder. "
                .. "Stop completely and hold Right Shift + B to reverse and clear it "
                .. "(in Realistic mode, full jams must be cleared on foot near the header with Right Shift + C)."
        self:showNotification(title, msg, 0, true, "CLOGGING_INTRO")
        return
    end

    -- TRIGGER 15: Borrowed contract combine Tier 1-4 onboarding
    if not self.seenTutorials["CONTRACT_TIER"]
        and RHM_HarvestTracker and RHM_HarvestTracker.isMissionCombine
        and RHM_HarvestTracker.isMissionCombine(combineVehicle) then
        self:triggerEventTutorial(
            "CONTRACT_TIER",
            "rhm_tut_contract_tier_title", "CONTRACT COMBINE PACKAGE",
            "rhm_tut_contract_tier_msg",
            "Borrowed contract combines spawn with their own electronics package (Tier 1–4). Contract grain is protected from elevator quality bonuses and penalties.",
            0
        )
        return
    end

    -- TRIGGER 16: Grain Quality Classes & Elevator Grading onboarding
    local qMode = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.grainQualityMode) or 3
    if not self.seenTutorials["GRAIN_QUALITY"] and qMode >= 2
        and (mType == "grain" or mType == "root" or mType == "grape" or mType == "olive")
        and ((spec.trip and (spec.trip.harvestedLiters or 0) >= 500)
            or (spec.data and (spec.data.grainGrade or 0) >= 1 and isHarvesting and self.harvestActiveRunTime >= 8000)) then
        self:triggerEventTutorial(
            "GRAIN_QUALITY",
            "rhm_tut_quality_title", "GRAIN QUALITY & GRADING",
            "rhm_tut_quality_msg",
            "Harvested grain, roots, and grapes/olives are tracked as Classes 1–4 (+5% / 0% / -8% / -16% at sale). Quality blends cleanly through trailers and silos.",
            0
        )
        return
    end

    -- TRIGGER 17: Over-dry crop shattering/cracking risk (< minDry)
    local mMinDry = (spec.data and spec.data.moistureMinDry) or 0
    if isMoistureEnabled and mType == "grain" and not self.seenTutorials["OVERDRY_CROP"]
        and isHarvesting and moisture > 0.1 and mMinDry > 0 and moisture < (mMinDry - 0.3) then
        self:triggerEventTutorial(
            "OVERDRY_CROP",
            "rhm_tut_overdry_title", "OVER-DRY CROP RISK",
            "rhm_tut_overdry_msg",
            "Crop moisture dropped below the safe drying floor! Over-dry kernels shatter and crack more easily. Lower rotor RPM or open the concave slightly in Shift+K.",
            0
        )
        return
    end

    -- TRIGGER 18: Sticky/wet soil dirt tare warning for root crops
    local soilWetRatio = (spec.data and spec.data.soilWetnessRatio) or 0
    if isMoistureEnabled and mType == "root" and not self.seenTutorials["STICKY_SOIL"]
        and isHarvesting and soilWetRatio > 0.36 then
        self:triggerEventTutorial(
            "STICKY_SOIL",
            "rhm_tut_sticky_soil_title", "STICKY WET SOIL",
            "rhm_tut_sticky_soil_msg",
            "Wet soil clings to tubers and roots, raising Dirt Tare % and dragging down Quality Class. Wait for drier soil or increase cleaning blower/roller speed.",
            0
        )
        return
    end
end

---EN: Event-driven one-shot tutorial trigger usable outside the combine tick (probes, Shift+K, etc.).
---UA: Подієвий одноразовий тригер підказки, придатний поза тіком комбайна (щупи, Shift+K тощо).
function RHM_NotificationManager:triggerEventTutorial(tutKey, titleKey, titleFallback, msgKey, msgFallback, durationMs)
    if self.activeNotification ~= nil then
        return false
    end
    if self.settings and self.settings.getEnableTutorials and not self.settings:getEnableTutorials() then
        return false
    end
    if (self.cooldownTimer or 0) > 0 then
        return false
    end
    if self.seenTutorials and self.seenTutorials[tutKey] then
        return false
    end
    local title = (g_i18n and g_i18n:hasText(titleKey)) and g_i18n:getText(titleKey) or titleFallback
    local msg = (g_i18n and g_i18n:hasText(msgKey)) and g_i18n:getText(msgKey) or msgFallback
    self:showNotification(title, msg, durationMs or 0, true, tutKey)
    return true
end

local function resetNotificationTextState()
    setTextBold(false)
    setTextColor(1, 1, 1, 1)
    setTextAlignment(RenderText.ALIGN_LEFT)
    if setTextVerticalAlignment ~= nil and RenderText ~= nil and RenderText.VERTICAL_ALIGN_BASELINE ~= nil then
        setTextVerticalAlignment(RenderText.VERTICAL_ALIGN_BASELINE)
    end
    if setTextWrapWidth ~= nil then
        setTextWrapWidth(0)
    end
    if setTextLineHeightScale ~= nil and RenderText ~= nil and RenderText.DEFAULT_LINE_HEIGHT_SCALE ~= nil then
        setTextLineHeightScale(RenderText.DEFAULT_LINE_HEIGHT_SCALE)
    end
    if setTextLineBounds ~= nil then
        setTextLineBounds(0, 0)
    end
    if setTextFirstLineIndentation ~= nil then
        setTextFirstLineIndentation(0)
    end
    if setTextClipArea ~= nil then
        setTextClipArea(0, 0, 1, 1)
    end
end

local function drawProbeShadowedText(x, y, fs, text, r, g, b, a, align, bold)
    local pxX = g_pixelSizeX or (1 / 1920)
    local pxY = g_pixelSizeY or (1 / 1080)
    setTextAlignment(align or RenderText.ALIGN_LEFT)
    if setTextVerticalAlignment ~= nil and RenderText ~= nil and RenderText.VERTICAL_ALIGN_BASELINE ~= nil then
        setTextVerticalAlignment(RenderText.VERTICAL_ALIGN_BASELINE)
    end
    setTextBold(bold == true)
    setTextColor(0.0, 0.0, 0.0, 0.85 * (a or 1.0))
    renderText(x + pxX, y - pxY, fs, text)
    setTextColor(r, g, b, a or 1.0)
    renderText(x, y, fs, text)
end

function RHM_NotificationManager:drawProbeRectOutline(x, y, w, h, r, g, b, a)
    local pxW = g_pixelSizeX or (1 / 1920)
    local pxH = g_pixelSizeY or (1 / 1080)
    self:drawRect(x, y, w, pxH, r, g, b, a)
    self:drawRect(x, y + h - pxH, w, pxH, r, g, b, a)
    self:drawRect(x, y, pxW, h, r, g, b, a)
    self:drawRect(x + w - pxW, y, pxW, h, r, g, b, a)
end

function RHM_NotificationManager:drawProbeKeyValueRow(padX, rightX, y, fs, label, value, vr, vg, vb, alpha, drawSep, rowW)
    if drawSep then
        local pxH = g_pixelSizeY or (1 / 1080)
        self:drawRect(padX, y + fs * 1.15, rowW, pxH, 1.0, 1.0, 1.0, 0.07 * alpha)
    end
    drawProbeShadowedText(padX, y, fs, label, 0.80, 0.81, 0.82, alpha, RenderText.ALIGN_LEFT, false)
    drawProbeShadowedText(rightX, y, fs, value, vr or 1.0, vg or 1.0, vb or 1.0, alpha, RenderText.ALIGN_RIGHT, true)
end

function RHM_NotificationManager:drawProbeReport(n)
    local uiScale = (g_gameSettings ~= nil and g_gameSettings:getValue("uiScale")) or 1.0
    local isSoil = (n.isSoil == true)
    local isValid = (n.valid == true)
    local isContainer = (n.isContainer == true)

    local timer = n.timer or 0
    local durationMs = math.max(1, n.durationMs or 8000)
    local fadeIn = math.min(1.0, timer / 160.0)
    local remaining = math.max(0.0, durationMs - timer)
    local fadeOut = (n.isPersistent == true) and 1.0 or math.min(1.0, remaining / 450.0)
    local alpha = math.max(0.0, math.min(1.0, math.min(fadeIn, fadeOut)))
    if alpha <= 0.005 then
        return
    end

    local cardW = (isValid and 0.258 or 0.244) * uiScale
    local cardH = (isValid and ((isContainer and not n.hasQuality) and 0.238 or 0.304) or 0.162) * uiScale
    local cardX = (1.0 - cardW) * 0.5
    local cardY = (1.0 - cardH) * 0.55

    local pxW = g_pixelSizeX or (1 / 1920)
    local pxH = g_pixelSizeY or (1 / 1080)

    local nativeBg, nativeGreen, nativeAmber = getProbeNativePalette()
    local bgR = nativeBg[1] or 0.0097
    local bgG = nativeBg[2] or 0.0097
    local bgB = nativeBg[3] or 0.0097
    local bgA = (nativeBg[4] or 0.84) * alpha
    self._probeBgColor[1] = bgR
    self._probeBgColor[2] = bgG
    self._probeBgColor[3] = bgB
    self._probeBgColor[4] = bgA

    resetNotificationTextState()

    -- 1. Rounded dark glass background + subtle outer glass border
    self:drawPanelBackground(cardX, cardY, cardW, cardH, self._probeBgColor)
    self:drawProbeRectOutline(cardX, cardY, cardW, cardH, 1.0, 1.0, 1.0, 0.12 * alpha)

    -- 2. Top instrument accent stripe (amber for Grain, green for Soil tool)
    local isSoilVisual = (n.isSoilTool == true) or isSoil
    local accentR, accentG, accentB = nativeAmber[1], nativeAmber[2], nativeAmber[3]
    if isSoilVisual then
        accentR, accentG, accentB = nativeGreen[1], nativeGreen[2], nativeGreen[3]
    end
    self:drawRect(cardX + 4 * pxW, cardY + cardH - 2 * pxH, cardW - 8 * pxW, 2 * pxH, accentR, accentG, accentB, 0.94 * alpha)

    local padX = cardX + 0.013 * uiScale
    local rightX = cardX + cardW - 0.013 * uiScale
    local innerW = cardW - 0.026 * uiScale
    local topY = cardY + cardH - 0.028 * uiScale
    local centerX = cardX + cardW * 0.5

    -- 3. Header: instrument icon + bold title + source badge + 1px divider
    local iconH = 0.019 * uiScale
    local iconW = iconH / (g_screenAspectRatio or (16 / 9))
    local iconOv = isSoilVisual and self.probeSoilIconOverlay or self.probeGrainIconOverlay
    if iconOv ~= nil then
        iconOv:setPosition(padX, topY - 0.003 * uiScale)
        iconOv:setDimension(iconW, iconH)
        iconOv:setColor(accentR, accentG, accentB, alpha)
        iconOv:render()
    end

    drawProbeShadowedText(padX + iconW + 0.006 * uiScale, topY, 0.0140 * uiScale, n.instrumentTitle, 1.0, 1.0, 1.0, alpha, RenderText.ALIGN_LEFT, true)
    drawProbeShadowedText(rightX, topY + 0.001 * uiScale, 0.0114 * uiScale, n.sourceTag, accentR, accentG, accentB, alpha, RenderText.ALIGN_RIGHT, true)

    local divY = topY - 0.010 * uiScale
    self:drawRect(padX, divY, innerW, pxH, 1.0, 1.0, 1.0, 0.12 * alpha)

    local fsRow   = 0.0126 * uiScale
    local fsSmall = 0.0116 * uiScale

    if not isValid then
        -- Invalid / Soil-Only target feedback
        drawProbeShadowedText(padX, divY - 0.027 * uiScale, fsRow, n.targetTitle, nativeAmber[1], nativeAmber[2], nativeAmber[3], alpha, RenderText.ALIGN_LEFT, true)

        if n.statusBadge ~= "" and n.statusBadge ~= "--" then
            local bW = 0.072 * uiScale
            local bH = 0.020 * uiScale
            local bX = rightX - bW
            local bY = divY - 0.032 * uiScale
            self:drawRect(bX, bY, bW, bH, bgR, bgG, bgB, 0.48 * alpha)
            self:drawProbeRectOutline(bX, bY, bW, bH, nativeAmber[1], nativeAmber[2], nativeAmber[3], 0.88 * alpha)
            drawProbeShadowedText(bX + bW * 0.5, bY + 0.005 * uiScale, 0.0106 * uiScale, n.statusBadge, nativeAmber[1], nativeAmber[2], nativeAmber[3], alpha, RenderText.ALIGN_CENTER, true)
        end

        drawProbeShadowedText(padX, divY - 0.056 * uiScale, fsSmall, n.forecastText, 0.88, 0.89, 0.90, alpha, RenderText.ALIGN_LEFT, false)
    else
        -- Full structured telemetry report
        local sr, sg, sb = getProbeSeverityColor(n.severity)
        local heroY = divY - 0.037 * uiScale
        drawProbeShadowedText(padX, heroY, 0.028 * uiScale, n.heroStr, sr, sg, sb, alpha, RenderText.ALIGN_LEFT, true)
        drawProbeShadowedText(padX + 0.084 * uiScale, heroY + 0.005 * uiScale, 0.0112 * uiScale, n.primaryLabel, 0.84, 0.85, 0.86, alpha, RenderText.ALIGN_LEFT, true)

        local badgeW = 0.068 * uiScale
        local badgeH = 0.021 * uiScale
        local badgeX = rightX - badgeW
        local badgeY = heroY + 0.001 * uiScale
        self:drawRect(badgeX, badgeY, badgeW, badgeH, bgR, bgG, bgB, 0.48 * alpha)
        self:drawProbeRectOutline(badgeX, badgeY, badgeW, badgeH, sr, sg, sb, 0.88 * alpha)
        local btr, btg, btb = sr, sg, sb
        if n.severity == 3 then
            btr, btg, btb = 1.0, 0.36, 0.36
        end
        drawProbeShadowedText(badgeX + badgeW * 0.5, heroY + 0.006 * uiScale, 0.0110 * uiScale, n.statusBadge, btr, btg, btb, alpha, RenderText.ALIGN_CENTER, true)

        -- Visual moisture gauge bar + white safe limit tick
        local gaugeH = 0.0068 * uiScale
        local gaugeY = heroY - 0.016 * uiScale
        local minScale, maxScale = 5.0, 32.0
        if n.limitPct > 45.0 then
            minScale, maxScale = 30.0, 88.0
        elseif isSoil or n.limitPct > 25.0 then
            minScale, maxScale = 10.0, 48.0
        end
        local valFrac = math.max(0.0, math.min(1.0, (n.primaryPct - minScale) / (maxScale - minScale)))
        local limFrac = math.max(0.0, math.min(1.0, (n.limitPct - minScale) / (maxScale - minScale)))

        self:drawRect(padX, gaugeY, innerW, gaugeH, 1.0, 1.0, 1.0, 0.14 * alpha)
        self:drawRect(padX, gaugeY, innerW * valFrac, gaugeH, sr, sg, sb, 0.95 * alpha)
        if (n.minDryPct or 0.0) > 0.0 and n.minDryPct > minScale and n.minDryPct < maxScale then
            local minFrac = math.max(0.0, math.min(1.0, (n.minDryPct - minScale) / (maxScale - minScale)))
            self:drawRect(padX + innerW * minFrac - 0.0009 * uiScale, gaugeY - 0.0020 * uiScale, 0.0018 * uiScale, gaugeH + 0.004 * uiScale, 0.98, 0.56, 0.16, 0.90 * alpha)
        end
        self:drawRect(padX + innerW * limFrac - 0.0011 * uiScale, gaugeY - 0.0025 * uiScale, 0.0022 * uiScale, gaugeH + 0.005 * uiScale, 1.0, 1.0, 1.0, 0.95 * alpha)

        local rowStep = 0.0216 * uiScale
        local rowY = gaugeY - 0.025 * uiScale

        if isSoil then
            self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblLocation, n.targetTitle, 1.0, 1.0, 1.0, alpha, false, innerW)
            rowY = rowY - rowStep
            self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblLimitTrend, n.limitAndTrend, 0.94, 0.94, 0.94, alpha, true, innerW)
            rowY = rowY - rowStep
            local dr, dg, db = 1.0, 1.0, 1.0
            if n.dragPct > 15 then
                dr, dg, db = 0.95, 0.28, 0.02
            end
            self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblDrag, n.dragStr, dr, dg, db, alpha, true, innerW)
            rowY = rowY - rowStep
            self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblMicro, n.microText, 0.94, 0.94, 0.94, alpha, true, innerW)
            rowY = rowY - rowStep
            self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblWindow, n.forecastText, 0.06, 0.56, 0.88, alpha, true, innerW)
        elseif isContainer then
            self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblCrop, n.targetTitle, 1.0, 1.0, 1.0, alpha, false, innerW)
            rowY = rowY - rowStep
            self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblSafeLimit, n.limitOnlyStr, 0.94, 0.94, 0.94, alpha, true, innerW)
            if n.hasQuality == true then
                rowY = rowY - rowStep
                local gr, gg, gb = 1.0, 1.0, 1.0
                if n.grainGrade == 1 then
                    gr, gg, gb = nativeGreen[1], nativeGreen[2], nativeGreen[3]
                elseif n.grainGrade == 3 then
                    gr, gg, gb = nativeAmber[1], nativeAmber[2], nativeAmber[3]
                elseif n.grainGrade == 4 then
                    gr, gg, gb = 0.95, 0.28, 0.22
                end
                self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblGrade, n.gradeStr, gr, gg, gb, alpha, true, innerW)
                rowY = rowY - rowStep
                self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.impLabel, n.impStr, 0.96, 0.96, 0.96, alpha, true, innerW)
                rowY = rowY - rowStep
                self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.crkLabel, n.crkStr, 0.96, 0.96, 0.96, alpha, true, innerW)
            end
        else
            self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblCrop, n.targetTitle, 1.0, 1.0, 1.0, alpha, false, innerW)
            rowY = rowY - rowStep
            self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblLimitTrend, n.limitAndTrend, 0.94, 0.94, 0.94, alpha, true, innerW)
            rowY = rowY - rowStep
            self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblDew, n.strawText, 1.0, 1.0, 1.0, alpha, true, innerW)
            rowY = rowY - rowStep
            self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblMicro, n.microText, 0.94, 0.94, 0.94, alpha, true, innerW)
            rowY = rowY - rowStep
            self:drawProbeKeyValueRow(padX, rightX, rowY, fsRow, n.lblWindow, n.forecastText, 0.06, 0.56, 0.88, alpha, true, innerW)
        end

        -- Advice strip with left severity bar (fit text cleanly inside innerW)
        local pillY = cardY + 0.044 * uiScale
        local pillH = 0.025 * uiScale
        self:drawRect(padX, pillY, innerW, pillH, bgR, bgG, bgB, 0.42 * alpha)
        self:drawRect(padX, pillY, 0.0025 * uiScale, pillH, sr, sg, sb, 0.98 * alpha)
        local advText = tostring(n.adviceText or "")
        local advFs = fsSmall
        local maxAdvW = innerW - 0.014 * uiScale
        if getTextWidth ~= nil and advText ~= "" and getTextWidth(advFs, advText) > maxAdvW then
            advFs = fsSmall * 0.88
            if getTextWidth(advFs, advText) > maxAdvW then
                local len = (utf8Strlen and utf8Strlen(advText)) or #advText
                while len > 1 do
                    len = len - 1
                    local cand = (utf8Substr and utf8Substr(advText, 0, len) or string.sub(advText, 1, len)) .. "…"
                    if getTextWidth(advFs, cand) <= maxAdvW then
                        advText = cand
                        break
                    end
                end
            end
        end
        drawProbeShadowedText(padX + 0.008 * uiScale, pillY + 0.007 * uiScale, advFs, advText, 0.98, 0.98, 0.98, alpha, RenderText.ALIGN_LEFT, true)
    end

    -- 4. Footer: subtle divider + [Enter]/[A] OK dismiss prompt + smooth auto-fade progress bar
    local botDivY = cardY + 0.036 * uiScale
    self:drawRect(padX, botDivY, innerW, pxH, COLOR_DIVIDER[1], COLOR_DIVIDER[2], COLOR_DIVIDER[3], COLOR_DIVIDER[4] * alpha)

    local glyphH = 0.015 * uiScale
    local glyphW = glyphH / (g_screenAspectRatio or (16 / 9))
    local glyph = self:getProbeCloseGlyph(glyphW, glyphH)
    local okText = "OK"
    local okSize = 0.0116 * uiScale
    local textSpacing = self:scalePixelToScreenWidth(6)
    local okTextW = getTextWidth ~= nil and getTextWidth(okSize, okText) or (#okText * okSize * 0.5)
    local footerY = cardY + 0.013 * uiScale

    local hasPager = (n.pageCount or 1) > 1
    if hasPager then
        local pagerStr = string.format("< %d / %d >", n.pageIndex or 1, n.pageCount or 1)
        drawProbeShadowedText(padX, footerY + glyphH * 0.20, okSize, pagerStr, accentR, accentG, accentB, alpha, RenderText.ALIGN_LEFT, true)
    end

    if glyph ~= nil then
        local gw = glyph:getGlyphWidth()
        local totalW = gw + textSpacing + okTextW
        local gx = hasPager and (rightX - totalW) or (centerX - totalW * 0.5)
        glyph:setPosition(gx, footerY)
        glyph:draw()
        drawProbeShadowedText(gx + gw + textSpacing, footerY + glyphH * 0.20, okSize, okText, 0.96, 0.96, 0.96, alpha, RenderText.ALIGN_LEFT, true)
    else
        local mW = self:scalePixelToScreenWidth(16)
        local mH = glyphH
        local totalW = mW + textSpacing + okTextW
        local mX = hasPager and (rightX - totalW) or (centerX - totalW * 0.5)
        self:drawBorderedRect(mX, footerY, mW, mH, COLOR_BUTTON_BG[1], COLOR_BUTTON_BG[2], COLOR_BUTTON_BG[3], COLOR_BUTTON_BG[4] * alpha,
            COLOR_BUTTON_BORDER[1], COLOR_BUTTON_BORDER[2], COLOR_BUTTON_BORDER[3], COLOR_BUTTON_BORDER[4] * alpha)
        drawProbeShadowedText(mX + mW + textSpacing, footerY + mH * 0.20, okSize, okText, 0.96, 0.96, 0.96, alpha, RenderText.ALIGN_LEFT, true)
    end

    -- Sleek 2px bottom countdown progress bar (hidden for persistent silo pager views)
    if not n.isPersistent then
        local remFrac = math.max(0.0, math.min(1.0, remaining / durationMs))
        self:drawRect(padX, cardY + 0.005 * uiScale, innerW * remFrac, 2 * pxH, accentR, accentG, accentB, 0.85 * alpha)
    end

    resetNotificationTextState()
end

---EN: Draws the notification panel on screen
---UA: Малює панель сповіщень на екрані
function RHM_NotificationManager:draw()
    local notification = self.activeNotification
    if not notification then return end

    if not self.roundedOverlay or not self.rectOverlay or not self.probeGrainIconOverlay or not self.probeSoilIconOverlay then
        self:load()
    end

    if notification.isProbeReport == true then
        self:drawProbeReport(notification)
        return
    end

    if notification.text == nil then return end

    resetNotificationTextState()

    local panelX = notification.panelX
    local panelY = notification.panelY
    local panelWidth = notification.panelWidth
    local dynamicHeight = notification.dynamicHeight
    local padding = notification.padding
    local titleLines = notification.titleLines
    local hasTitle = notification.hasTitle
    local lines = notification.lines

    local titleTextSize = notification.titleTextSize
    local titleLineHeight = notification.titleLineHeight
    local textSize = notification.textSize
    local lineHeight = notification.lineHeight

    local padTop = notification.padTop or self:scalePixelToScreenHeight(12)
    local gapAfterTitle = notification.gapAfterTitle or self:scalePixelToScreenHeight(7)
    local titleDividerHeight = notification.titleDividerHeight or math.max(self:scalePixelToScreenHeight(1.5), 1 / (g_screenHeight or 1080))
    local gapAfterTopDivider = notification.gapAfterTopDivider or self:scalePixelToScreenHeight(9)
    local gapBeforeBottomDivider = notification.gapBeforeBottomDivider or self:scalePixelToScreenHeight(9)
    local gapBeforeFooter = notification.gapBeforeFooter or self:scalePixelToScreenHeight(7)
    local closeGlyphHeight = notification.closeGlyphHeight or self:scalePixelToScreenHeight(16)
    local closeGlyphWidth = self:scalePixelToScreenWidth(16)

    -- 1. Draw authentic 3-part rounded dark glass background (matching HUD capsule)
    self:drawPanelBackground(panelX, panelY, panelWidth, dynamicHeight, COLOR_BG)

    local centerX = panelX + panelWidth * 0.5
    local currentY = panelY + dynamicHeight - padTop

    -- 2. Render Title in crisp emerald green with accent line
    if hasTitle then
        setTextAlignment(RenderText.ALIGN_CENTER)
        setTextVerticalAlignment(RenderText.VERTICAL_ALIGN_TOP)
        setTextBold(true)
        setTextColor(COLOR_TITLE[1], COLOR_TITLE[2], COLOR_TITLE[3], COLOR_TITLE[4])

        for _, line in ipairs(titleLines) do
            renderText(centerX, currentY, titleTextSize, line)
            currentY = currentY - titleLineHeight
        end

        currentY = currentY - gapAfterTitle
        local dividerWidth = panelWidth - padding * 2
        local dividerY = currentY - titleDividerHeight * 0.5
        -- Emerald accent divider line under title
        self:drawRect(panelX + padding, dividerY, dividerWidth, titleDividerHeight, COLOR_ACCENT[1], COLOR_ACCENT[2], COLOR_ACCENT[3], COLOR_ACCENT[4])

        currentY = currentY - gapAfterTopDivider
    end

    -- 3. Render Centered Body Text in pure crisp white
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextVerticalAlignment(RenderText.VERTICAL_ALIGN_TOP)
    setTextBold(false)
    setTextColor(COLOR_TEXT[1], COLOR_TEXT[2], COLOR_TEXT[3], COLOR_TEXT[4])

    for _, line in ipairs(lines) do
        renderText(centerX, currentY, textSize, line)
        currentY = currentY - lineHeight
    end

    -- 4. Render Bottom Divider and Footer Prompt
    if hasTitle then
        currentY = currentY - gapBeforeBottomDivider
        local dividerWidth = panelWidth - padding * 2
        local bottomDividerY = currentY - titleDividerHeight * 0.5
        -- Subtle metallic divider line above footer
        self:drawRect(panelX + padding, bottomDividerY, dividerWidth, titleDividerHeight, COLOR_DIVIDER[1], COLOR_DIVIDER[2], COLOR_DIVIDER[3], COLOR_DIVIDER[4])

        currentY = currentY - gapBeforeFooter

        -- 5. Footer: Input Glyph + "OK"
        local glyph = self:getNotificationCloseGlyph(closeGlyphWidth, closeGlyphHeight)
        local okText = "OK"
        local okTextSize = textSize
        local textSpacing = self:scalePixelToScreenWidth(6)
        local okTextWidth = getTextWidth ~= nil and getTextWidth(okTextSize, okText) or (#okText * okTextSize * 0.5)

        local footerY = currentY - closeGlyphHeight

        if glyph ~= nil then
            local glyphWidth = glyph:getGlyphWidth()
            local totalFooterW = glyphWidth + textSpacing + okTextWidth
            local glyphX = centerX - totalFooterW * 0.5
            glyph:setPosition(glyphX, footerY)
            glyph:draw()

            setTextAlignment(RenderText.ALIGN_LEFT)
            setTextVerticalAlignment(RenderText.VERTICAL_ALIGN_MIDDLE)
            setTextBold(true)
            setTextColor(COLOR_OK[1], COLOR_OK[2], COLOR_OK[3], COLOR_OK[4])
            renderText(glyphX + glyphWidth + textSpacing, footerY + closeGlyphHeight * 0.5, okTextSize, okText)
        else
            -- Fallback button badge: [ Enter ] OK
            local mWidth = self:scalePixelToScreenWidth(16)
            local mHeight = closeGlyphHeight
            local totalFooterW = mWidth + textSpacing + okTextWidth
            local mX = centerX - totalFooterW * 0.5
            local mY = footerY

            self:drawBorderedRect(mX, mY, mWidth, mHeight, COLOR_BUTTON_BG[1], COLOR_BUTTON_BG[2], COLOR_BUTTON_BG[3], COLOR_BUTTON_BG[4], COLOR_BUTTON_BORDER[1],
                COLOR_BUTTON_BORDER[2], COLOR_BUTTON_BORDER[3], COLOR_BUTTON_BORDER[4])
            self:drawRect(mX + self:scalePixelToScreenWidth(2), mY + mHeight * 0.5, (mWidth - self:scalePixelToScreenWidth(4)) * 0.5, (mHeight * 0.5) -
                self:scalePixelToScreenHeight(2), COLOR_ACCENT[1], COLOR_ACCENT[2], COLOR_ACCENT[3], 0.90)

            setTextAlignment(RenderText.ALIGN_LEFT)
            setTextVerticalAlignment(RenderText.VERTICAL_ALIGN_MIDDLE)
            setTextBold(true)
            setTextColor(COLOR_OK[1], COLOR_OK[2], COLOR_OK[3], COLOR_OK[4])
            renderText(mX + mWidth + textSpacing, mY + mHeight * 0.5, okTextSize, okText)
        end
    end

    -- Reset engine render states
    resetNotificationTextState()
end

function RHM_NotificationManager:mouseEvent(posX, posY, isDown, isUp, button)
    if not self.activeNotification then return false end

    if self.activeNotification.isProbeReport == true then
        if isDown and (self.activeNotification.pageCount or 1) > 1 then
            if button == Input.MOUSE_BUTTON_WHEEL_UP then
                self:stepProbePage(-1)
                return true
            elseif button == Input.MOUSE_BUTTON_WHEEL_DOWN then
                self:stepProbePage(1)
                return true
            end
        end
        if isDown and button == Input.MOUSE_BUTTON_RIGHT then
            self:dismissNotification()
            return true
        end
        if isDown and button == Input.MOUSE_BUTTON_LEFT then
            self:dismissNotification()
            return false
        end
        return false
    end

    -- Close on any left or right mouse click down
    if isDown and (button == Input.MOUSE_BUTTON_LEFT or button == Input.MOUSE_BUTTON_RIGHT) then
        self:dismissNotification()
        return true
    end

    return false
end

function RHM_NotificationManager:keyEvent(unicode, sym, modifier, isDown)
    if not self.activeNotification then return false end

    if isDown and self.activeNotification.isProbeReport == true and (self.activeNotification.pageCount or 1) > 1 then
        if sym == Input.KEY_left or sym == Input.KEY_a or sym == Input.KEY_pageup then
            self:stepProbePage(-1)
            return true
        elseif sym == Input.KEY_right or sym == Input.KEY_d or sym == Input.KEY_pagedown then
            self:stepProbePage(1)
            return true
        end
    end

    if isDown and (sym == Input.KEY_return or sym == Input.KEY_space or sym == Input.KEY_esc) then
        self:dismissNotification()
        return true
    end

    return false
end
