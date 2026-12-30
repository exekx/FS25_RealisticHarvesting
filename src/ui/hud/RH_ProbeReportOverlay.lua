-- EN: Standalone handheld 3D moisture probe popup overlay (Variant D1: Classic Recessed LCD).
--     Owns report state, hold-to-measure progress capsule, silo-only cursor/camera lock,
--     mouse/keyboard routing, watchdog, and zero-allocation rendering.
-- UA: Самостійний оверлей звіту 3D-щупів вологості (Варіант D1: Classic Recessed LCD).
--     Володіє станом звіту, капсулою прогресу утримання, курсором/блокуванням камери для силосу,
--     обробкою миші/клавіатури, watchdog та рендером без алокацій у циклах.

RH_ProbeReportOverlay = {}
RH_ProbeReportOverlay.INSTANCE = nil

local ProbeReportOverlay_mt = Class(RH_ProbeReportOverlay)

local FILL = RH_UITheme.FILL
local TXT  = RH_UITheme.TXT

local function getProbeL10n(key, fallback)
    if g_i18n ~= nil and g_i18n.hasText ~= nil and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback or key
end

local function formatProbeTemp(tempC)
    local t = tonumber(tempC)
    if t == nil then
        return "--"
    end
    if g_i18n ~= nil and g_i18n.formatTemperature ~= nil then
        return g_i18n:formatTemperature(t, 1)
    end
    return string.format("%.1f °C", t)
end

local function getSeverityColors(severity)
    if severity == 4 then
        return FILL.ice, TXT.ice, FILL.cyanBadgeBg, FILL.ice
    elseif severity == 3 then
        return FILL.red, TXT.red, FILL.redBg, FILL.redBrd
    elseif severity == 2 then
        return FILL.orange, TXT.orange, FILL.amberBg, FILL.amberBrd
    elseif severity == 1 then
        return FILL.amber, TXT.amber, FILL.amberBg, FILL.amberBrd
    end
    return FILL.lime, TXT.limeBright, FILL.limeDarkBg, FILL.limeDarkBrd
end

local function getGradeColors(grade)
    if grade == 1 then
        return FILL.limeDarkBg, FILL.limeDarkBrd, TXT.limeBright
    elseif grade == 3 then
        return FILL.amberBg, FILL.amberBrd, TXT.amber
    elseif grade == 4 then
        return FILL.redBg, FILL.redBrd, TXT.red
    end
    return FILL.btnBg, FILL.btnBrd, TXT.white
end

local function drawProbeText(x, y, fs, text, color, align, bold, alpha)
    setTextAlignment(align or RenderText.ALIGN_LEFT)
    if setTextVerticalAlignment ~= nil and RenderText ~= nil and RenderText.VERTICAL_ALIGN_BASELINE ~= nil then
        setTextVerticalAlignment(RenderText.VERTICAL_ALIGN_BASELINE)
    end
    setTextBold(bold == true)
    local a = (color[4] or 1.0) * (alpha or 1.0)
    setTextColor(color[1], color[2], color[3], a)
    renderText(x, y, fs, text)
end

local function fitProbeText(str, maxW, fs, bold)
    if RH_UIWidgets and RH_UIWidgets.utf8FitText then
        return RH_UIWidgets.utf8FitText(str, maxW, fs, bold)
    end
    return str or ""
end

local function isPointInRect(r, mx, my)
    return r ~= nil and r.active == true and mx >= r.x and mx <= (r.x + r.w) and my >= r.y and my <= (r.y + r.h)
end

local function getGamepadConfirmState()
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

function RH_ProbeReportOverlay.new(modDirectory)
    local self = setmetatable({}, ProbeReportOverlay_mt)

    self.modDirectory = modDirectory or g_currentModDirectory
    self.activeReport = nil

    self.roundedOverlay = nil
    self.chassisUVs = nil
    self.arrowLeftUVs = nil
    self.arrowRightUVs = nil
    self.rectOverlay = nil
    self.probeGrainIconOverlay = nil
    self.probeSoilIconOverlay = nil

    self._cursorActive = false
    self._playerLocked = false
    self._lockedInputComponent = nil
    self._suppressScanUntilMs = 0
    self._mouseX = -1
    self._mouseY = -1
    self._closeRect = { x = 0, y = 0, w = 0, h = 0, active = false }
    self._prevRect  = { x = 0, y = 0, w = 0, h = 0, active = false }
    self._nextRect  = { x = 0, y = 0, w = 0, h = 0, active = false }
    self._scanState = { active = false, progress = 0.0, isSoil = false }
    self.gamepadButtonDownLast = false

    return self
end

function RH_ProbeReportOverlay:load()
    local atlasPath = Utils.getFilename("textures/rh_atlas.dds", self.modDirectory)

    if not self.roundedOverlay then
        self.roundedOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
    end
    if not self.chassisUVs and RH_UIWidgets and RH_UIWidgets.createChassisUVs then
        self.chassisUVs = RH_UIWidgets.createChassisUVs()
    end
    if not self.arrowLeftUVs then
        self.arrowLeftUVs = GuiUtils.getUVs({840, 624, 9, 9}, {1024, 1024})
    end
    if not self.arrowRightUVs then
        self.arrowRightUVs = GuiUtils.getUVs({856, 624, 9, 9}, {1024, 1024})
    end
    if not self.rectOverlay then
        local bgUVs = GuiUtils.getUVs({516, 260, 56, 56}, {1024, 1024})
        self.rectOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
        if bgUVs then
            self.rectOverlay:setUVs(bgUVs)
        end
    end
    if not self.probeGrainIconOverlay then
        self.probeGrainIconOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
        self.probeGrainIconOverlay:setUVs(GuiUtils.getUVs({192, 256, 64, 64}, {1024, 1024}))
    end
    if not self.probeSoilIconOverlay then
        self.probeSoilIconOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
        self.probeSoilIconOverlay:setUVs(GuiUtils.getUVs({64, 320, 64, 64}, {1024, 1024}))
    end
end

function RH_ProbeReportOverlay:delete()
    self:setCursorActive(false)
    self:clearScanProgress()
    self._suppressScanUntilMs = 0
    self.activeReport = nil

    if self.roundedOverlay then
        self.roundedOverlay:delete()
        self.roundedOverlay = nil
    end
    self.chassisUVs = nil
    self.arrowLeftUVs = nil
    self.arrowRightUVs = nil
    if self.rectOverlay then
        self.rectOverlay:delete()
        self.rectOverlay = nil
    end
    if self.probeGrainIconOverlay then
        self.probeGrainIconOverlay:delete()
        self.probeGrainIconOverlay = nil
    end
    if self.probeSoilIconOverlay then
        self.probeSoilIconOverlay:delete()
        self.probeSoilIconOverlay = nil
    end
end

function RH_ProbeReportOverlay:hasActiveReport()
    return self.activeReport ~= nil
end

function RH_ProbeReportOverlay:isCursorActive()
    return self._cursorActive == true
end

function RH_ProbeReportOverlay:isScanBlocked()
    if self._cursorActive == true or (self.activeReport ~= nil and self.activeReport.isSilo == true) then
        return true
    end
    return (g_time or 0) < (self._suppressScanUntilMs or 0)
end

function RH_ProbeReportOverlay:setScanProgress(progress, isSoil)
    local s = self._scanState
    s.active = true
    s.progress = math.max(0.0, math.min(1.0, progress or 0.0))
    s.isSoil = (isSoil == true)
end

function RH_ProbeReportOverlay:clearScanProgress()
    local s = self._scanState
    s.active = false
    s.progress = 0.0
end

function RH_ProbeReportOverlay:setCursorActive(active)
    local want = (active == true)
    if want then
        if not self._cursorActive then
            self._cursorActive = true
            if g_inputBinding and g_inputBinding.setShowMouseCursor then
                g_inputBinding:setShowMouseCursor(true)
            end
            local lp = g_localPlayer
            if lp and lp.inputComponent and lp.inputComponent.lock and not lp.inputComponent.locked then
                lp.inputComponent:lock()
                self._playerLocked = true
                self._lockedInputComponent = lp.inputComponent
            end
        end
    else
        if self._playerLocked then
            self._playerLocked = false
            local ic = self._lockedInputComponent or (g_localPlayer and g_localPlayer.inputComponent)
            self._lockedInputComponent = nil
            if ic and ic.unlock then
                ic:unlock()
            end
        end
        if self._cursorActive then
            self._cursorActive = false
            local guiOpen = g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible()
            local mgr = g_realisticHarvestManager
            local mgrCursor = mgr and (mgr.isCursorVisible or (mgr.calibrationGUI and mgr.calibrationGUI.isOpen))
            if not guiOpen and not mgrCursor and g_inputBinding and g_inputBinding.setShowMouseCursor then
                g_inputBinding:setShowMouseCursor(false)
            end
        end
        self._closeRect.active = false
        self._prevRect.active = false
        self._nextRect.active = false
    end
end

function RH_ProbeReportOverlay:dismiss(suppressMs)
    local blockMs = tonumber(suppressMs) or 250
    if blockMs > 0 then
        self._suppressScanUntilMs = (g_time or 0) + blockMs
    end
    self.activeReport = nil
    self:setCursorActive(false)
end

function RH_ProbeReportOverlay:showReport(reading, durationMs)
    if reading == nil then
        return
    end

    local isValid = (reading.valid == true)

    local function buildPageData(pageReading, persistentFlag, pageDuration)
        local pIsSoil = (pageReading.mode == "soil")
        local pIsSoilTool = (pageReading.instrumentMode == "soil") or pIsSoil
        local pIsValid = (pageReading.valid == true)
        local pIsSilo = (pageReading.isSilo == true)
        local pPrimary = pageReading.primaryPct or 0.0
        local pLimit = pageReading.limitPct or 14.5
        local pMinDry = pageReading.minDryPct or 0.0
        local pDrag = pageReading.dragPct or 0.0

        local pLimitOnly = (pMinDry > 0.0)
            and string.format("%.1f–%.1f%%", pMinDry, pLimit)
            or string.format("<= %.1f%%", pLimit)

        local pInstrument = pIsSoilTool
            and getProbeL10n("rh_probe_hud_soil_title", "SOIL MOISTURE PROBE")
            or getProbeL10n("rh_probe_hud_grain_title", "GRAIN MOISTURE METER")
        local pSource = tostring(pageReading.sourceTag or "")
        if pSource == "" then
            pSource = pIsSoil
                and getProbeL10n("rh_probe_badge_soil", "SOIL")
                or getProbeL10n("rh_probe_badge_grain", "GRAIN")
        end

        local scaleMin, scaleMax = 5.0, 32.0
        if pLimit > 45.0 then
            scaleMin, scaleMax = 30.0, 88.0
        elseif pIsSoil or pLimit > 25.0 then
            scaleMin, scaleMax = 10.0, 48.0
        end
        local scaleMinStr = string.format("%.0f%%", scaleMin)
        local scaleMaxStr = string.format("%.0f%%", scaleMax)
        local scaleOptStr = (pMinDry > 0.0)
            and string.format("OPT %.1f–%.1f%%", pMinDry, pLimit)
            or string.format("MAX <= %.1f%%", pLimit)

        local pHasQ = (pageReading.hasQuality == true)
        local pGrade = math.max(1, math.min(4, math.floor(tonumber(pageReading.grainGrade) or 2)))
        local rawMod = tonumber(pageReading.qualityPriceMod) or 0.0
        local pMod = math.floor(rawMod * 100.0 + ((rawMod >= 0) and 0.5 or -0.5))
        local pModSign = (pMod > 0) and "+" or ""
        local pGradeStr, pImpLabel, pCrkLabel, pImpStr, pCrkStr = "", "", "", "", ""
        if pHasQ then
            local rhSets = g_realisticHarvestManager and g_realisticHarvestManager.settings
            local qModeP = (rhSets and rhSets.grainQualityMode) or 3
            local classText = getProbeL10n("rh_quality_class_" .. tostring(pGrade), "Class " .. tostring(pGrade))
            if qModeP == 3 then
                pGradeStr = string.format("%s (%s%d%%)", classText, pModSign, pMod)
            else
                pGradeStr = classText
            end
            if RH_GrainQualityManager ~= nil and RH_GrainQualityManager.getQualityLabels ~= nil then
                pImpLabel, pCrkLabel = RH_GrainQualityManager.getQualityLabels(pageReading.qualityMachineType)
            elseif pageReading.qualityMachineType == "root" then
                pImpLabel = getProbeL10n("rh_quality_dirt_short", "Dirt Tare")
                pCrkLabel = getProbeL10n("rh_quality_bruise_short", "Bruised")
            elseif pageReading.qualityMachineType == "specialty" then
                pImpLabel = getProbeL10n("rh_quality_leaves_short", "Leaves")
                pCrkLabel = getProbeL10n("rh_quality_bruise_short", "Bruised")
            else
                pImpLabel = getProbeL10n("rh_quality_impurity_short", "Trash")
                pCrkLabel = getProbeL10n("rh_quality_cracked_short", "Cracked")
            end
            pImpStr = string.format("%.1f%%", pageReading.impurityPct or 0.0)
            pCrkStr = string.format("%.1f%%", pageReading.crackedPct or 0.0)
        end

        local strawText = tostring(pageReading.strawText or "--")
        local strawWarn = false
        if not pIsSoil and strawText ~= "--" and strawText ~= "" then
            strawWarn = (pageReading.strawPct or 0.0) > 30.0
        end

        return {
            isPersistent = (persistentFlag == true),
            isSilo = pIsSilo,
            durationMs = pageDuration,
            timer = 0,
            mode = pIsSoil and "soil" or "grain",
            isSoil = pIsSoil,
            isSoilTool = pIsSoilTool,
            isContainer = (pageReading.isContainer == true),
            hasQuality = pHasQ,
            grainGrade = pGrade,
            gradeStr = pGradeStr,
            lblGrade = getProbeL10n("rh_probe_lbl_grade", "Quality Grade"),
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
            scaleMin = scaleMin,
            scaleMax = scaleMax,
            scaleMinStr = scaleMinStr,
            scaleOptStr = scaleOptStr,
            scaleMaxStr = scaleMaxStr,
            heroStr = string.format("%.1f%%", pPrimary),
            limitOnlyStr = pLimitOnly,
            tempStr = formatProbeTemp(pageReading.sampleTempC),
            soilTypeText = tostring(pageReading.soilTypeText or "--"),
            strawText = strawText,
            strawWarn = strawWarn,
            dragPct = pDrag,
            dragStr = string.format("+%.0f%%", pDrag),
            microText = tostring(pageReading.microText or "--"),
            forecastText = tostring(pageReading.forecastText or ""),
            adviceText = tostring(pageReading.adviceText or ""),
            statusBadge = tostring(pageReading.statusBadge or ""),
            severity = pageReading.severity or 0,
            lblSafeLimit = (pMinDry > 0.0)
                and getProbeL10n("rh_probe_lbl_range", "Safe")
                or getProbeL10n("rh_probe_lbl_limit", "Safe <="),
            lblTemp = getProbeL10n("rh_probe_lbl_temp", "Temperature"),
            lblSoilType = getProbeL10n("rh_probe_lbl_soil_type", "Soil Type"),
            lblDrag = getProbeL10n("rh_probe_lbl_drag", "Share Drag"),
            lblDew = getProbeL10n("rh_probe_lbl_dew", "Straw / Dew"),
            lblMicro = getProbeL10n("rh_probe_lbl_micro", "Microclimate"),
            pageStr = "1 / 1",
            footerHint = "ESC",
        }
    end

    local parsedDuration = tonumber(durationMs)
    local isSiloReport = (reading.isSilo == true)
    local isPersistent = isSiloReport or (reading.isPersistent == true) or (parsedDuration ~= nil and parsedDuration <= 0)
    local displayDuration = isPersistent and 60000 or math.max(1500, parsedDuration or (isValid and 8000 or 4500))

    if type(reading.siloPages) == "table" and #reading.siloPages > 0 then
        local pages = {}
        local nPages = #reading.siloPages
        for i = 1, nPages do
            local pData = buildPageData(reading.siloPages[i], true, 60000)
            pData.isSilo = true
            pData.pageStr = string.format("%d / %d", i, nPages)
            pData.footerHint = "ESC"
            pages[i] = pData
        end
        local pageIdx = math.max(1, math.min(nPages, math.floor(tonumber(reading.siloPageIdx) or 1)))
        local active = {}
        for k, v in pairs(pages[pageIdx]) do
            active[k] = v
        end
        active.pages = pages
        active.pageIndex = pageIdx
        active.pageCount = nPages
        active.pageStr = string.format("%d / %d", pageIdx, nPages)
        active.isSilo = true
        active.isPersistent = true
        active.durationMs = 60000
        active.timer = 0
        self.activeReport = active
        self:setCursorActive(true)
        rh_log(string.format("RH [ProbeOverlay]: Displaying persistent silo probe report (%d pages)", nPages))
    else
        local single = buildPageData(reading, isPersistent, displayDuration)
        single.pageIndex = 1
        single.pageCount = 1
        single.isSilo = isSiloReport
        self.activeReport = single
        self:setCursorActive(isSiloReport)
        rh_log(string.format("RH [ProbeOverlay]: Displaying probe report (mode=%s, valid=%s, silo=%s, duration=%dms)",
            tostring(reading.mode), tostring(isValid), tostring(isSiloReport), displayDuration))
    end
end

function RH_ProbeReportOverlay:stepPage(delta)
    local n = self.activeReport
    if not (n and n.pages ~= nil and (n.pageCount or 0) > 1) then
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
    n.pageStr = string.format("%d / %d", nextIdx, n.pageCount)
    n.isPersistent = true
    n.isSilo = true
    n.timer = math.max(n.timer or 0, 200)
    return true
end

function RH_ProbeReportOverlay:update(dt)
    if self._cursorActive then
        local guiOpen = g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible()
        local inVehicle = g_localPlayer and g_localPlayer.getCurrentVehicle and g_localPlayer:getCurrentVehicle() ~= nil
        local validSilo = (self.activeReport ~= nil and self.activeReport.isSilo == true)
        if guiOpen or inVehicle or not validSilo then
            if self.activeReport ~= nil then
                self:dismiss()
            else
                self:setCursorActive(false)
            end
        end
    end

    local r = self.activeReport
    if not r then
        return
    end

    local isGamepadDown = getGamepadConfirmState()
    if isGamepadDown and not self.gamepadButtonDownLast then
        self:dismiss()
        self.gamepadButtonDownLast = true
        return
    end
    self.gamepadButtonDownLast = isGamepadDown

    r.timer = (r.timer or 0) + (dt or 0)
    if not r.isPersistent and r.timer >= (r.durationMs or 8000) then
        self:dismiss()
    end
end

function RH_ProbeReportOverlay:mouseEvent(posX, posY, isDown, isUp, button)
    local n = self.activeReport
    if not n then
        return false
    end

    local mx = posX or -1
    local my = posY or -1
    self._mouseX = mx
    self._mouseY = my

    if isDown and (n.pageCount or 1) > 1 then
        if button == Input.MOUSE_BUTTON_WHEEL_UP then
            self:stepPage(-1)
            return true
        elseif button == Input.MOUSE_BUTTON_WHEEL_DOWN then
            self:stepPage(1)
            return true
        end
    end

    if n.isSilo == true then
        if button == Input.MOUSE_BUTTON_RIGHT and isDown then
            self:dismiss()
            return true
        end
        if button == Input.MOUSE_BUTTON_LEFT then
            if isDown then
                if isPointInRect(self._closeRect, mx, my) then
                    self:dismiss()
                    return true
                end
                if isPointInRect(self._prevRect, mx, my) then
                    self:stepPage(-1)
                    return true
                end
                if isPointInRect(self._nextRect, mx, my) then
                    self:stepPage(1)
                    return true
                end
                return true
            end
            if isUp then
                return true
            end
        end
        return false
    end

    -- Non-silo probe report: do NOT dismiss on LMB so holding LMB starts a fresh scan cleanly.
    if isDown and button == Input.MOUSE_BUTTON_RIGHT then
        self:dismiss()
        return true
    end
    return false
end

function RH_ProbeReportOverlay:keyEvent(unicode, sym, modifier, isDown)
    local n = self.activeReport
    if not (isDown and n) then
        return false
    end

    if (n.pageCount or 1) > 1 then
        if sym == Input.KEY_left or sym == Input.KEY_a or sym == Input.KEY_pageup then
            self:stepPage(-1)
            return true
        elseif sym == Input.KEY_right or sym == Input.KEY_d or sym == Input.KEY_pagedown then
            self:stepPage(1)
            return true
        end
    end

    if sym == Input.KEY_return or sym == Input.KEY_space or sym == Input.KEY_esc then
        self:dismiss()
        return true
    end

    return false
end

function RH_ProbeReportOverlay:drawRect(x, y, w, h, r, g, b, a)
    if not self.rectOverlay then
        return
    end
    self.rectOverlay:setPosition(x, y)
    self.rectOverlay:setDimension(w, h)
    self.rectOverlay:setColor(r, g, b, a or 1.0)
    self.rectOverlay:render()
end

function RH_ProbeReportOverlay:drawRectOutline(x, y, w, h, r, g, b, a)
    local pxW = g_pixelSizeX or (1 / 1920)
    local pxH = g_pixelSizeY or (1 / 1080)
    self:drawRect(x, y, w, pxH, r, g, b, a)
    self:drawRect(x, y + h - pxH, w, pxH, r, g, b, a)
    self:drawRect(x, y, pxW, h, r, g, b, a)
    self:drawRect(x + w - pxW, y, pxW, h, r, g, b, a)
end

function RH_ProbeReportOverlay:drawMetricTile(tx, ty, tw, th, label, value, valColor, uiScale, alpha)
    local a = alpha or 1.0
    local cb = FILL.cardBrd
    self:drawRect(tx, ty, tw, th, FILL.cardInner[1], FILL.cardInner[2], FILL.cardInner[3], a)
    self:drawRectOutline(tx, ty, tw, th, cb[1], cb[2], cb[3], a)

    local pad = 0.007 * uiScale
    local maxW = tw - pad * 2
    local lblFs = 0.0086 * uiScale
    local valFs = 0.0110 * uiScale
    local lblText = fitProbeText(label, maxW, lblFs, false)
    local valText = fitProbeText(value, maxW, valFs, true)

    drawProbeText(tx + pad, ty + th - 0.0155 * uiScale, lblFs, lblText, TXT.muted, RenderText.ALIGN_LEFT, false, a)
    drawProbeText(tx + pad, ty + 0.0115 * uiScale, valFs, valText, valColor, RenderText.ALIGN_LEFT, true, a)
end

function RH_ProbeReportOverlay:drawScanProgress(progress, isSoil)
    local uiScale = (g_gameSettings ~= nil and g_gameSettings:getValue("uiScale")) or 1.0
    local pxW = g_pixelSizeX or (1 / 1920)
    local pxH = g_pixelSizeY or (1 / 1080)
    local p = math.max(0.0, math.min(1.0, progress or 0.0))

    local w = 0.132 * uiScale
    local h = 0.032 * uiScale
    local x = (1.0 - w) * 0.5
    local y = 0.420

    local accent = isSoil and FILL.lime or FILL.amber
    local accentTxt = isSoil and TXT.limeBright or TXT.amber

    RH_UIWidgets.resetTextState()

    self:drawRect(x, y, w, h, FILL.screen[1], FILL.screen[2], FILL.screen[3], 0.96)
    self:drawRectOutline(x, y, w, h, FILL.chassisBrd[1], FILL.chassisBrd[2], FILL.chassisBrd[3], 1.0)
    self:drawRect(x, y, 3 * pxW, h, accent[1], accent[2], accent[3], 1.0)

    local padX = 0.009 * uiScale
    local innerW = w - padX * 2
    local lbl = getProbeL10n("rh_probe_scanning", "MEASURING...")
    local pctStr = string.format("%d%%", math.floor(p * 100.0 + 0.5))

    drawProbeText(x + padX, y + h - 0.0145 * uiScale, 0.0094 * uiScale, lbl, TXT.white, RenderText.ALIGN_LEFT, true)
    drawProbeText(x + w - padX, y + h - 0.0145 * uiScale, 0.0094 * uiScale, pctStr, accentTxt, RenderText.ALIGN_RIGHT, true)

    local barY = y + 0.007 * uiScale
    local barH = math.max(4 * pxH, 0.0048 * uiScale)
    self:drawRect(x + padX, barY, innerW, barH, FILL.trackEmpty[1], FILL.trackEmpty[2], FILL.trackEmpty[3], 1.0)
    if p > 0.001 then
        self:drawRect(x + padX, barY, innerW * p, barH, accent[1], accent[2], accent[3], 1.0)
    end

    RH_UIWidgets.resetTextState()
end

function RH_ProbeReportOverlay:draw()
    local scan = self._scanState
    if scan.active == true then
        if not self.rectOverlay then
            self:load()
        end
        self:drawScanProgress(scan.progress, scan.isSoil)
    end

    local n = self.activeReport
    if not n then
        return
    end
    if not self.roundedOverlay or not self.rectOverlay or not self.probeGrainIconOverlay or not self.probeSoilIconOverlay then
        self:load()
    end

    self:drawReport(n)
end

function RH_ProbeReportOverlay:drawReport(n)
    local uiScale = (g_gameSettings ~= nil and g_gameSettings:getValue("uiScale")) or 1.0
    local isSoil = (n.isSoil == true)
    local isValid = (n.valid == true)
    local isContainer = (n.isContainer == true)
    local isSilo = (n.isSilo == true)
    local isSoilVisual = (n.isSoilTool == true) or isSoil

    local timer = n.timer or 0
    local durationMs = math.max(1, n.durationMs or 8000)
    local fadeIn = math.min(1.0, timer / 140.0)
    local remaining = math.max(0.0, durationMs - timer)
    local fadeOut = (n.isPersistent == true) and 1.0 or math.min(1.0, remaining / 400.0)
    local alpha = math.max(0.0, math.min(1.0, math.min(fadeIn, fadeOut)))
    if alpha <= 0.005 then
        return
    end

    local pxW = g_pixelSizeX or (1 / 1920)
    local pxH = g_pixelSizeY or (1 / 1080)
    local aspect = g_screenAspectRatio or (16 / 9)
    local mx = self._mouseX
    local my = self._mouseY

    local cardW = (isValid and 0.284 or 0.256) * uiScale
    local cardH
    if not isValid then
        cardH = 0.162 * uiScale
    elseif isContainer and not n.hasQuality then
        cardH = 0.264 * uiScale
    elseif isContainer and n.hasQuality then
        cardH = 0.330 * uiScale
    else
        cardH = 0.302 * uiScale
    end
    local cardX = (1.0 - cardW) * 0.5
    local cardY = (1.0 - cardH) * 0.54

    local toolFill = isSoilVisual and FILL.lime or FILL.amber
    local toolTxt  = isSoilVisual and TXT.limeBright or TXT.amber
    local toolBg   = isSoilVisual and FILL.limeDarkBg or FILL.amberBg
    local toolBrd  = isSoilVisual and FILL.limeDarkBrd or FILL.amberBrd

    RH_UIWidgets.resetTextState()

    -- 1. Outer OEM matte chassis (#222222 9-slice or crisp bordered rect fallback)
    local drewChassis = false
    if self.roundedOverlay and self.chassisUVs and RH_UIWidgets and RH_UIWidgets.drawChassis9Slice then
        local cW = 10 * pxW * uiScale
        local cH = 10 * pxH * uiScale
        drewChassis = RH_UIWidgets.drawChassis9Slice(self.roundedOverlay, self.chassisUVs, cardX, cardY, cardW, cardH, cW, cH, alpha)
    end
    if not drewChassis then
        self:drawRect(cardX, cardY, cardW, cardH, FILL.chassis[1], FILL.chassis[2], FILL.chassis[3], alpha)
        self:drawRectOutline(cardX, cardY, cardW, cardH, FILL.chassisBrd[1], FILL.chassisBrd[2], FILL.chassisBrd[3], alpha)
    end

    -- 2. Inset inner OEM screen (#181818)
    local bezelX = 5 * pxW
    local bezelY = 5 * pxH
    local scrX = cardX + bezelX
    local scrY = cardY + bezelY
    local scrW = cardW - bezelX * 2
    local scrH = cardH - bezelY * 2
    self:drawRect(scrX, scrY, scrW, scrH, FILL.screen[1], FILL.screen[2], FILL.screen[3], alpha)
    self:drawRectOutline(scrX, scrY, scrW, scrH, FILL.cardBrd[1], FILL.cardBrd[2], FILL.cardBrd[3], alpha)

    -- 3. Header strip (#151515 + left 3px tool accent + icon + title + source pill + silo-only red ×)
    local hdrH = 0.032 * uiScale
    local hdrY = scrY + scrH - hdrH
    self:drawRect(scrX + pxW, hdrY, scrW - pxW * 2, hdrH - pxH, FILL.cardBg[1], FILL.cardBg[2], FILL.cardBg[3], alpha)
    self:drawRect(scrX + pxW, hdrY, 3 * pxW, hdrH - pxH, toolFill[1], toolFill[2], toolFill[3], alpha)
    self:drawRect(scrX + pxW, hdrY, scrW - pxW * 2, pxH, FILL.cardBrd[1], FILL.cardBrd[2], FILL.cardBrd[3], alpha)

    local padX = 0.011 * uiScale
    local hdrRightX = scrX + scrW - padX

    -- Silo-only red × close button
    local closeRect = self._closeRect
    if isSilo then
        local cSizeH = 0.019 * uiScale
        local cSizeW = cSizeH / aspect
        local cX = scrX + scrW - cSizeW - 0.007 * uiScale
        local cY = hdrY + (hdrH - cSizeH) * 0.5
        closeRect.x = cX
        closeRect.y = cY
        closeRect.w = cSizeW
        closeRect.h = cSizeH
        closeRect.active = true
        local cCol = isPointInRect(closeRect, mx, my) and FILL.closeHover or FILL.closeBg
        self:drawRect(cX, cY, cSizeW, cSizeH, cCol[1], cCol[2], cCol[3], alpha)
        self:drawRectOutline(cX, cY, cSizeW, cSizeH, FILL.redBrd[1], FILL.redBrd[2], FILL.redBrd[3], alpha)
        drawProbeText(cX + cSizeW * 0.5, cY + cSizeH * 0.24, 0.0116 * uiScale, "×", TXT.white, RenderText.ALIGN_CENTER, true, alpha)
        hdrRightX = cX - 0.006 * uiScale
    else
        closeRect.active = false
    end

    -- Tool icon + bold uppercase title
    local iconH = 0.017 * uiScale
    local iconW = iconH / aspect
    local iconX = scrX + padX
    local iconY = hdrY + (hdrH - iconH) * 0.5
    local iconOv = isSoilVisual and self.probeSoilIconOverlay or self.probeGrainIconOverlay
    if iconOv ~= nil then
        iconOv:setPosition(iconX, iconY)
        iconOv:setDimension(iconW, iconH)
        iconOv:setColor(toolFill[1], toolFill[2], toolFill[3], alpha)
        iconOv:render()
    end

    -- Source pill (right-aligned)
    local srcFs = 0.0090 * uiScale
    local srcPadX = 0.006 * uiScale
    local rawSrcW = (getTextWidth ~= nil and getTextWidth(srcFs, n.sourceTag)) or (#n.sourceTag * srcFs * 0.55)
    local srcW = math.min(scrW * 0.36, rawSrcW + srcPadX * 2)
    local srcH = 0.0175 * uiScale
    local srcX = hdrRightX - srcW
    local srcY = hdrY + (hdrH - srcH) * 0.5
    local fittedSrc = fitProbeText(n.sourceTag, srcW - srcPadX * 1.4, srcFs, true)
    self:drawRect(srcX, srcY, srcW, srcH, toolBg[1], toolBg[2], toolBg[3], alpha)
    self:drawRectOutline(srcX, srcY, srcW, srcH, toolBrd[1], toolBrd[2], toolBrd[3], alpha)
    drawProbeText(srcX + srcW * 0.5, srcY + 0.0046 * uiScale, srcFs, fittedSrc, toolTxt, RenderText.ALIGN_CENTER, true, alpha)

    local titleX = iconX + iconW + 0.006 * uiScale
    local titleMaxW = math.max(0.03, srcX - titleX - 0.006 * uiScale)
    local titleFs = 0.0110 * uiScale
    local fittedTitle = fitProbeText(n.instrumentTitle, titleMaxW, titleFs, true)
    drawProbeText(titleX, hdrY + 0.0108 * uiScale, titleFs, fittedTitle, TXT.white, RenderText.ALIGN_LEFT, true, alpha)

    -- 4. Footer strip (#101010 + top 1px border + clickable ‹ N / M › pager for multi-crop silos + ESC hint)
    local ftrH = 0.030 * uiScale
    local ftrY = scrY
    self:drawRect(scrX + pxW, ftrY + pxH, scrW - pxW * 2, ftrH - pxH, FILL.trackBg[1], FILL.trackBg[2], FILL.trackBg[3], alpha)
    self:drawRect(scrX + pxW, ftrY + ftrH - pxH, scrW - pxW * 2, pxH, FILL.cardBrd[1], FILL.cardBrd[2], FILL.cardBrd[3], alpha)

    local hasPager = (n.pageCount or 1) > 1
    local prevRect = self._prevRect
    local nextRect = self._nextRect
    if hasPager then
        local btnH = 0.019 * uiScale
        local btnW = btnH * 1.15 / aspect
        local btnY = ftrY + (ftrH - btnH) * 0.5 + pxH
        local pX = scrX + padX

        prevRect.x = pX
        prevRect.y = btnY
        prevRect.w = btnW
        prevRect.h = btnH
        prevRect.active = true
        local prevHover = isPointInRect(prevRect, mx, my)
        local pBg = prevHover and FILL.btnHover or FILL.btnBg
        local pBr = prevHover and FILL.btnHoverBrd or FILL.btnBrd
        self:drawRect(pX, btnY, btnW, btnH, pBg[1], pBg[2], pBg[3], alpha)
        self:drawRectOutline(pX, btnY, btnW, btnH, pBr[1], pBr[2], pBr[3], alpha)
        local gW = 9 * pxW * uiScale
        local gH = 9 * pxH * uiScale
        if self.roundedOverlay and self.arrowLeftUVs and RH_UIWidgets and RH_UIWidgets.renderSlice then
            local pCol = prevHover and FILL.white or FILL.iconLight
            RH_UIWidgets.renderSlice(self.roundedOverlay, pX + (btnW - gW) * 0.5, btnY + (btnH - gH) * 0.5, gW, gH,
                self.arrowLeftUVs, pCol[1], pCol[2], pCol[3], alpha)
        else
            drawProbeText(pX + btnW * 0.5, btnY + 0.0046 * uiScale, 0.0112 * uiScale, "<", TXT.white, RenderText.ALIGN_CENTER, true, alpha)
        end

        local cntX = pX + btnW + 0.019 * uiScale
        drawProbeText(cntX, btnY + 0.0052 * uiScale, 0.0102 * uiScale, n.pageStr, TXT.white, RenderText.ALIGN_CENTER, true, alpha)

        local nX = pX + btnW + 0.038 * uiScale
        nextRect.x = nX
        nextRect.y = btnY
        nextRect.w = btnW
        nextRect.h = btnH
        nextRect.active = true
        local nextHover = isPointInRect(nextRect, mx, my)
        local nBg = nextHover and FILL.btnHover or FILL.btnBg
        local nBr = nextHover and FILL.btnHoverBrd or FILL.btnBrd
        self:drawRect(nX, btnY, btnW, btnH, nBg[1], nBg[2], nBg[3], alpha)
        self:drawRectOutline(nX, btnY, btnW, btnH, nBr[1], nBr[2], nBr[3], alpha)
        if self.roundedOverlay and self.arrowRightUVs and RH_UIWidgets and RH_UIWidgets.renderSlice then
            local nCol = nextHover and FILL.white or FILL.iconLight
            RH_UIWidgets.renderSlice(self.roundedOverlay, nX + (btnW - gW) * 0.5, btnY + (btnH - gH) * 0.5, gW, gH,
                self.arrowRightUVs, nCol[1], nCol[2], nCol[3], alpha)
        else
            drawProbeText(nX + btnW * 0.5, btnY + 0.0046 * uiScale, 0.0112 * uiScale, ">", TXT.white, RenderText.ALIGN_CENTER, true, alpha)
        end
    else
        prevRect.active = false
        nextRect.active = false
    end

    -- Right-side [ESC] keycap pill
    local keyFs = 0.0090 * uiScale
    local keyText = n.footerHint or "ESC"
    local rawKW = (getTextWidth ~= nil and getTextWidth(keyFs, keyText)) or (#keyText * keyFs * 0.6)
    local keyW = rawKW + 0.010 * uiScale
    local keyH = 0.017 * uiScale
    local keyX = scrX + scrW - padX - keyW
    local keyY = ftrY + (ftrH - keyH) * 0.5 + pxH
    self:drawRect(keyX, keyY, keyW, keyH, FILL.btnBg[1], FILL.btnBg[2], FILL.btnBg[3], alpha)
    self:drawRectOutline(keyX, keyY, keyW, keyH, FILL.btnBrd[1], FILL.btnBrd[2], FILL.btnBrd[3], alpha)
    drawProbeText(keyX + keyW * 0.5, keyY + 0.0044 * uiScale, keyFs, keyText, TXT.dim, RenderText.ALIGN_CENTER, true, alpha)

    -- 2px bottom countdown progress bar ONLY when auto-fading (never on silo reports)
    if not n.isPersistent then
        local remFrac = math.max(0.0, math.min(1.0, remaining / durationMs))
        local barW = (scrW - pxW * 2) * remFrac
        if barW > 0 then
            self:drawRect(scrX + pxW, ftrY + pxH, barW, 2 * pxH, toolFill[1], toolFill[2], toolFill[3], 0.90 * alpha)
        end
    end

    -- 5. Content region between header & footer
    local padY = 0.009 * uiScale
    local gapY = 0.008 * uiScale
    local x0 = scrX + padX
    local innerW = scrW - padX * 2
    local bodyTop = hdrY - padY
    local bodyBot = ftrY + ftrH + padY

    if not isValid then
        local boxH = bodyTop - bodyBot
        self:drawRect(x0, bodyBot, innerW, boxH, FILL.trackBg[1], FILL.trackBg[2], FILL.trackBg[3], alpha)
        self:drawRectOutline(x0, bodyBot, innerW, boxH, FILL.cardBrd[1], FILL.cardBrd[2], FILL.cardBrd[3], alpha)

        local tY = bodyBot + boxH - 0.028 * uiScale
        if n.statusBadge ~= "" and n.statusBadge ~= "--" then
            local bFs = 0.0094 * uiScale
            local rawBW = (getTextWidth ~= nil and getTextWidth(bFs, n.statusBadge)) or (#n.statusBadge * bFs * 0.6)
            local bW = math.min(innerW * 0.36, rawBW + 0.012 * uiScale)
            local bH = 0.019 * uiScale
            local bX = x0 + innerW - bW - 0.010 * uiScale
            local bY = tY - 0.004 * uiScale
            self:drawRect(bX, bY, bW, bH, FILL.amberBg[1], FILL.amberBg[2], FILL.amberBg[3], alpha)
            self:drawRectOutline(bX, bY, bW, bH, FILL.amberBrd[1], FILL.amberBrd[2], FILL.amberBrd[3], alpha)
            drawProbeText(bX + bW * 0.5, bY + 0.0052 * uiScale, bFs, n.statusBadge, TXT.amber, RenderText.ALIGN_CENTER, true, alpha)

            local maxTW = bX - (x0 + 0.010 * uiScale) - 0.006 * uiScale
            local tStr = fitProbeText(n.targetTitle, maxTW, 0.0122 * uiScale, true)
            drawProbeText(x0 + 0.010 * uiScale, tY, 0.0122 * uiScale, tStr, TXT.amber, RenderText.ALIGN_LEFT, true, alpha)
        else
            local tStr = fitProbeText(n.targetTitle, innerW - 0.020 * uiScale, 0.0122 * uiScale, true)
            drawProbeText(x0 + 0.010 * uiScale, tY, 0.0122 * uiScale, tStr, TXT.amber, RenderText.ALIGN_LEFT, true, alpha)
        end

        local hintStr = fitProbeText(n.forecastText, innerW - 0.020 * uiScale, 0.0106 * uiScale, false)
        drawProbeText(x0 + 0.010 * uiScale, bodyBot + 0.018 * uiScale, 0.0106 * uiScale, hintStr, TXT.text, RenderText.ALIGN_LEFT, false, alpha)

        RH_UIWidgets.resetTextState()
        return
    end

    -- 6. Recessed #101010 LCD Readout Module
    local sevFill, sevTxt, sevBg, sevBrd = getSeverityColors(n.severity)
    local lcdH = 0.098 * uiScale
    local lcdY = bodyTop - lcdH
    self:drawRect(x0, lcdY, innerW, lcdH, FILL.trackBg[1], FILL.trackBg[2], FILL.trackBg[3], alpha)
    self:drawRectOutline(x0, lcdY, innerW, lcdH, FILL.cardBrd[1], FILL.cardBrd[2], FILL.cardBrd[3], alpha)

    local lcdPadX = 0.010 * uiScale
    local lcdLeftX = x0 + lcdPadX
    local lcdRightX = x0 + innerW - lcdPadX

    drawProbeText(lcdLeftX, lcdY + lcdH - 0.018 * uiScale, 0.0088 * uiScale, n.primaryLabel, TXT.muted, RenderText.ALIGN_LEFT, true, alpha)
    drawProbeText(lcdLeftX, lcdY + 0.041 * uiScale, 0.030 * uiScale, n.heroStr, sevTxt, RenderText.ALIGN_LEFT, true, alpha)

    local bFs = 0.0094 * uiScale
    local rawBW = (getTextWidth ~= nil and getTextWidth(bFs, n.statusBadge)) or (#n.statusBadge * bFs * 0.6)
    local bW = math.min(innerW * 0.42, rawBW + 0.014 * uiScale)
    local bH = 0.0195 * uiScale
    local bX = lcdRightX - bW
    local bY = lcdY + lcdH - 0.029 * uiScale
    self:drawRect(bX, bY, bW, bH, sevBg[1], sevBg[2], sevBg[3], alpha)
    self:drawRectOutline(bX, bY, bW, bH, sevBrd[1], sevBrd[2], sevBrd[3], alpha)
    drawProbeText(bX + bW * 0.5, bY + 0.0052 * uiScale, bFs, n.statusBadge, sevTxt, RenderText.ALIGN_CENTER, true, alpha)

    local cropMaxW = innerW * 0.52
    local cropFs = 0.0114 * uiScale
    local cropFitted = fitProbeText(n.targetTitle, cropMaxW, cropFs, true)
    drawProbeText(lcdRightX, lcdY + 0.044 * uiScale, cropFs, cropFitted, TXT.white, RenderText.ALIGN_RIGHT, true, alpha)

    -- Moisture gauge bar inside LCD module (3-zone band + minDry tick + white limit tick)
    local gX = lcdLeftX
    local gW = innerW - lcdPadX * 2
    local gH = math.max(5 * pxH, 0.0072 * uiScale)
    local gY = lcdY + 0.023 * uiScale
    local minScale = n.scaleMin or 5.0
    local maxScale = n.scaleMax or 32.0
    local span = math.max(1.0, maxScale - minScale)
    local valFrac = math.max(0.0, math.min(1.0, (n.primaryPct - minScale) / span))
    local limFrac = math.max(0.0, math.min(1.0, (n.limitPct - minScale) / span))

    self:drawRect(gX, gY, gW, gH, FILL.trackEmpty[1], FILL.trackEmpty[2], FILL.trackEmpty[3], alpha)

    local bandStartFrac = ((n.minDryPct or 0.0) > 0.0)
        and math.max(0.0, math.min(limFrac, (n.minDryPct - minScale) / span))
        or math.max(0.0, limFrac - 0.18)
    if limFrac > bandStartFrac then
        local sb = FILL.sweetBand
        self:drawRect(gX + gW * bandStartFrac, gY, gW * (limFrac - bandStartFrac), gH, sb[1], sb[2], sb[3], sb[4] * alpha)
    end
    if valFrac > 0.002 then
        self:drawRect(gX, gY, gW * valFrac, gH, sevFill[1], sevFill[2], sevFill[3], alpha)
    end
    if (n.minDryPct or 0.0) > 0.0 and n.minDryPct > minScale and n.minDryPct < maxScale then
        local minFrac = (n.minDryPct - minScale) / span
        self:drawRect(gX + gW * minFrac - pxW, gY - 2 * pxH, 2 * pxW, gH + 4 * pxH,
            FILL.orange[1], FILL.orange[2], FILL.orange[3], alpha)
    end
    self:drawRect(gX + gW * limFrac - pxW, gY - 3 * pxH, 2 * pxW, gH + 6 * pxH, 1.0, 1.0, 1.0, alpha)

    local scFs = 0.0084 * uiScale
    local scY = lcdY + 0.0078 * uiScale
    drawProbeText(gX, scY, scFs, n.scaleMinStr, TXT.muted, RenderText.ALIGN_LEFT, false, alpha)
    drawProbeText(gX + gW * 0.5, scY, scFs, n.scaleOptStr, TXT.dim, RenderText.ALIGN_CENTER, false, alpha)
    drawProbeText(gX + gW, scY, scFs, n.scaleMaxStr, TXT.muted, RenderText.ALIGN_RIGHT, false, alpha)

    -- 7. Physical advice bar (pinned right above footer)
    local advH = 0.028 * uiScale
    local advY = bodyBot
    self:drawRect(x0, advY, innerW, advH, FILL.cardBg[1], FILL.cardBg[2], FILL.cardBg[3], alpha)
    self:drawRectOutline(x0, advY, innerW, advH, FILL.cardBrd[1], FILL.cardBrd[2], FILL.cardBrd[3], alpha)
    self:drawRect(x0, advY, 3 * pxW, advH, sevFill[1], sevFill[2], sevFill[3], alpha)
    local advFs = 0.0104 * uiScale
    local advText = fitProbeText(n.adviceText, innerW - 0.018 * uiScale, advFs, true)
    drawProbeText(x0 + 0.009 * uiScale, advY + 0.0092 * uiScale, advFs, advText, TXT.white, RenderText.ALIGN_LEFT, true, alpha)

    -- 8. Middle physical telemetry section
    local midTop = lcdY - gapY
    local midBot = advY + advH + gapY
    local midH = math.max(0.032 * uiScale, midTop - midBot)

    if isContainer then
        self:drawRect(x0, midBot, innerW, midH, FILL.cardBg[1], FILL.cardBg[2], FILL.cardBg[3], alpha)
        self:drawRectOutline(x0, midBot, innerW, midH, FILL.cardBrd[1], FILL.cardBrd[2], FILL.cardBrd[3], alpha)

        if n.hasQuality == true then
            local gBg, gBr, gTx = getGradeColors(n.grainGrade)
            local topRowY = midBot + midH - 0.023 * uiScale
            drawProbeText(x0 + 0.009 * uiScale, topRowY + 0.003 * uiScale, 0.0104 * uiScale,
                n.lblGrade, TXT.dim, RenderText.ALIGN_LEFT, false, alpha)

            local gpFs = 0.0098 * uiScale
            local rawGPW = (getTextWidth ~= nil and getTextWidth(gpFs, n.gradeStr)) or (#n.gradeStr * gpFs * 0.58)
            local gpW = math.min(innerW * 0.56, rawGPW + 0.014 * uiScale)
            local gpH = 0.019 * uiScale
            local gpX = x0 + innerW - 0.008 * uiScale - gpW
            local gpY = topRowY - 0.001 * uiScale
            local gFitted = fitProbeText(n.gradeStr, gpW - 0.008 * uiScale, gpFs, true)
            self:drawRect(gpX, gpY, gpW, gpH, gBg[1], gBg[2], gBg[3], alpha)
            self:drawRectOutline(gpX, gpY, gpW, gpH, gBr[1], gBr[2], gBr[3], alpha)
            drawProbeText(gpX + gpW * 0.5, gpY + 0.0048 * uiScale, gpFs, gFitted, gTx, RenderText.ALIGN_CENTER, true, alpha)

            local subPad = 0.007 * uiScale
            local subGap = 0.006 * uiScale
            local subW = (innerW - subPad * 2 - subGap) * 0.5
            local subH = math.max(0.036 * uiScale, midH - 0.038 * uiScale)
            local subY = midBot + subPad
            self:drawMetricTile(x0 + subPad, subY, subW, subH, n.impLabel, n.impStr, TXT.white, uiScale, alpha)
            self:drawMetricTile(x0 + subPad + subW + subGap, subY, subW, subH, n.crkLabel, n.crkStr, TXT.white, uiScale, alpha)
        else
            local cTextY = midBot + midH * 0.5 - 0.004 * uiScale
            drawProbeText(x0 + 0.010 * uiScale, cTextY, 0.0108 * uiScale, n.lblSafeLimit, TXT.dim, RenderText.ALIGN_LEFT, false, alpha)
            drawProbeText(x0 + innerW - 0.010 * uiScale, cTextY, 0.0114 * uiScale, n.limitOnlyStr, TXT.white, RenderText.ALIGN_RIGHT, true, alpha)
        end
    else
        local tGap = 0.006 * uiScale
        local tW = (innerW - tGap * 2) / 3.0
        if isSoil then
            local tempCol = (n.severity == 4) and TXT.ice or TXT.white
            local dragCol = TXT.limeBright
            if (n.dragPct or 0.0) > 25.0 then
                dragCol = TXT.red
            elseif (n.dragPct or 0.0) > 10.0 then
                dragCol = TXT.orange
            end
            self:drawMetricTile(x0, midBot, tW, midH, n.lblSoilType, n.soilTypeText, TXT.white, uiScale, alpha)
            self:drawMetricTile(x0 + tW + tGap, midBot, tW, midH, n.lblTemp, n.tempStr, tempCol, uiScale, alpha)
            self:drawMetricTile(x0 + (tW + tGap) * 2, midBot, tW, midH, n.lblDrag, n.dragStr, dragCol, uiScale, alpha)
        else
            local dewCol = (n.strawWarn == true) and TXT.amber or TXT.white
            self:drawMetricTile(x0, midBot, tW, midH, n.lblTemp, n.tempStr, TXT.white, uiScale, alpha)
            self:drawMetricTile(x0 + tW + tGap, midBot, tW, midH, n.lblDew, n.strawText, dewCol, uiScale, alpha)
            self:drawMetricTile(x0 + (tW + tGap) * 2, midBot, tW, midH, n.lblMicro, n.microText, TXT.text, uiScale, alpha)
        end
    end

    RH_UIWidgets.resetTextState()
end
