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

    addConsoleCommand("rhm_hint", "Show a tutorial hint manually [welcome|overload|loss|moisture|headland|upgrade]", "consoleCommandShowHint", self)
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
            "Harvesting speed is now dynamically controlled by crop density, engine power, and moisture. Press Shift+K to open " .. "the combine calibration terminal."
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
            "Excessive crop loss detected! Rotor speed, fan airflow, or sieve openings are misaligned for this crop. Press " .. "Shift+K to load an optimal factory preset."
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
            "Harvester upgrade packages are available at the vehicle shop: Tier 2 (Sensors & Profiles), Tier 3 (Telemetry & Loss " ..
            "Monitor), and Tier 4 (Opti-Harvest AI autopilot)."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: UPGRADE"
    elseif name == "HUD" or name == "HUD_DRAG" or name == "7" then
        local title = g_i18n:hasText("rhm_tut_hud_drag_title") and g_i18n:getText("rhm_tut_hud_drag_title") or "INTERACTIVE HUD"
        local msg = g_i18n:hasText("rhm_tut_hud_drag_msg") and g_i18n:getText("rhm_tut_hud_drag_msg") or
            "You can reposition the HUD anywhere by holding the Left Mouse Button (LMB) on the panel, or snap it cleanly beneath " .. "the F1 menu and screen edges."
        self:showNotification(title, msg, 0, false)
        return "Displayed hint: HUD_DRAG"
    elseif name == "TRIP" or name == "TRIP_COUNTER" or name == "8" then
        local title = g_i18n:hasText("rhm_tut_trip_title") and g_i18n:getText("rhm_tut_trip_title") or "FIELD JOB COUNTER"
        local msg = g_i18n:hasText("rhm_tut_trip_msg") and g_i18n:getText("rhm_tut_trip_msg") or
            "Press Shift+J to view your field yield summary, financial loss analysis, and fleet status. To quickly reset the " ..
            "counter for a new field, hold Shift+R for 1 second in the cab!"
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
            "engine load and severe grain losses. Press Shift+K to load an optimal factory preset.", "WHEAT")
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
    else
        return "Unknown hint name. Available: welcome, overload, loss, moisture, headland, upgrade, hud, trip, chopper, calib_warn, calib_ok, weed, slope, wear (or 1..14)"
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
            "Harvesting speed is now dynamically controlled by crop density, engine power, and moisture. Press Shift+K to open " .. "the combine calibration terminal."
        self:showNotification(title, msg, 0, true, "WELCOME")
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
                    for _, w in ipairs(warnings) do
                        local pKey = "rhm_ui_" .. tostring(w.param)
                        if w.param == "concave" then pKey = "rhm_ui_feeder_speed"
                        elseif w.param == "rotor" then pKey = "rhm_ui_rotor_speed"
                        elseif w.param == "fan" then pKey = "rhm_ui_fan_speed"
                        elseif w.param == "upperSieve" then pKey = "rhm_ui_upper_sieve"
                        elseif w.param == "lowerSieve" then pKey = "rhm_ui_lower_sieve"
                        end
                        local pLabel = (g_i18n:hasText(pKey) and g_i18n:getText(pKey)) or w.param
                        table.insert(badParams, pLabel)
                        if #badParams >= 2 then break end
                    end
                    local paramStr = table.concat(badParams, ", ")
                    local template = g_i18n:hasText("rhm_tut_calib_warn_params_msg") and g_i18n:getText("rhm_tut_calib_warn_params_msg") or
                        "Suboptimal settings detected for %s (%s out of tolerance)! Operating with misaligned components causes high power " ..
                        "drag and crop losses. Press Shift+K to calibrate."
                    msg = string.format(template, cropTitle, paramStr)
                else
                    local template = g_i18n:hasText("rhm_tut_calib_warn_msg") and g_i18n:getText("rhm_tut_calib_warn_msg") or
                        "The combine is not yet calibrated for %s! Operating with unadjusted clearance, rotor speed, or sieves causes extra " ..
                        "engine load and severe grain losses. Press Shift+K to load an optimal factory preset."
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
            "Excessive crop loss detected! Rotor speed, fan airflow, or sieve openings are misaligned for this crop. Press " .. "Shift+K to load an optimal factory preset."
        self:showNotification(title, msg, 0, true, "LOSS")
        return
    end

    -- TRIGGER 5: High Moisture (> 15% or Rain)
    local isRaining = g_currentMission and g_currentMission.environment and g_currentMission.environment.weather and g_currentMission.environment.weather:getIsRaining()
    if not self.seenTutorials["MOISTURE"] and isHarvesting and (moisture > 15.0 or isRaining) then
        local title = g_i18n:hasText("rhm_tut_moisture_title") and g_i18n:getText("rhm_tut_moisture_title") or "HIGH MOISTURE"
        local msg = g_i18n:hasText("rhm_tut_moisture_msg") and g_i18n:getText("rhm_tut_moisture_msg") or
            "Damp straw and grain require significantly more horsepower to thresh, reducing your harvesting speed and increasing " ..
            "loss risk. Harvest during dry conditions for optimal efficiency."
        self:showNotification(title, msg, 0, true, "MOISTURE")
        return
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
            "Harvester upgrade packages are available at the vehicle shop: Tier 2 (Sensors & Profiles), Tier 3 (Telemetry & Loss " ..
            "Monitor), and Tier 4 (Opti-Harvest AI autopilot)."
        self:showNotification(title, msg, 0, true, "UPGRADE_TIERS")
        return
    end

    -- TRIGGER 11: Interactive HUD Drag & Docking (after active harvesting run time >= 25s)
    if not self.seenTutorials["HUD_DRAG"] and self.harvestActiveRunTime >= 25000 then
        local title = g_i18n:hasText("rhm_tut_hud_drag_title") and g_i18n:getText("rhm_tut_hud_drag_title") or "INTERACTIVE HUD"
        local msg = g_i18n:hasText("rhm_tut_hud_drag_msg") and g_i18n:getText("rhm_tut_hud_drag_msg") or
            "You can reposition the HUD anywhere by holding the Left Mouse Button (LMB) on the panel, or snap it cleanly beneath " .. "the F1 menu and screen edges."
        self:showNotification(title, msg, 0, true, "HUD_DRAG")
        return
    end

    -- TRIGGER 12: Field Job Counter & Quick Reset (accumulated area >= 0.15 ha)
    local tripArea = (spec.trip and spec.trip.harvestedAreaHa) or 0
    if not self.seenTutorials["TRIP_COUNTER"] and tripArea >= 0.15 then
        local title = g_i18n:hasText("rhm_tut_trip_title") and g_i18n:getText("rhm_tut_trip_title") or "FIELD JOB COUNTER"
        local msg = g_i18n:hasText("rhm_tut_trip_msg") and g_i18n:getText("rhm_tut_trip_msg") or
            "Press Shift+J to view your field yield summary, financial loss analysis, and fleet status. To quickly reset the " ..
            "counter for a new field, hold Shift+R for 1 second in the cab!"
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
                .. "Stop completely and hold RShift+B to reverse and clear it "
                .. "(in Realistic mode, full jams must be cleared on foot near the header with RShift+C)."
        self:showNotification(title, msg, 0, true, "CLOGGING_INTRO")
        return
    end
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

---EN: Draws the notification panel on screen
---UA: Малює панель сповіщень на екрані
function RHM_NotificationManager:draw()
    local notification = self.activeNotification
    if not notification or notification.text == nil then return end

    if not self.roundedOverlay or not self.rectOverlay then
        self:load()
    end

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

    -- Close on any left or right mouse click down
    if isDown and (button == Input.MOUSE_BUTTON_LEFT or button == Input.MOUSE_BUTTON_RIGHT) then
        self:dismissNotification()
        return true
    end

    return false
end

function RHM_NotificationManager:keyEvent(unicode, sym, modifier, isDown)
    if not self.activeNotification then return false end

    if isDown and (sym == Input.KEY_return or sym == Input.KEY_space or sym == Input.KEY_escape) then
        self:dismissNotification()
        return true
    end

    return false
end
