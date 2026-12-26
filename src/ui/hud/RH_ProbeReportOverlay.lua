-- EN: Handheld 3D moisture probe popup report overlay (grain, silo pager, soil readings).
-- UA: Оверлей спливаючого звіту 3D-щупів вологості (зерно, силос із пагінацією, ґрунт).

local COLOR_ACCENT = (RHM_UIColors and RHM_UIColors.GREEN) or {0.61, 0.85, 0.15, 1.0}
local COLOR_DIVIDER = {1.00, 1.00, 1.00, 0.10}
local COLOR_BUTTON_BG = {0.0, 0.0, 0.0, 0.40}
local COLOR_BUTTON_BORDER = {1.00, 1.00, 1.00, 0.12}
local resetNotificationTextState = RH_UIWidgets.resetTextState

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
