-- EN: Live draggable in-game diagnostic overlay window (console: 'rhmDiag' / 'rhmUI').
--     Reuses RH_UIWidgets.resetTextState() instead of duplicating text-state reset logic.
-- UA: Живе перетягуване вікно діагностики поверх гри (консоль: 'rhmDiag' / 'rhmUI').
--     Перевикористовує RH_UIWidgets.resetTextState().

local resetDiagTextState = RH_UIWidgets.resetTextState
local COL = RHM_DiagnosticTool.COL
local CLOG_STATE_NAMES = RHM_DiagnosticTool.CLOG_STATE_NAMES
local CLOG_CAUSE_NAMES = RHM_DiagnosticTool.CLOG_CAUSE_NAMES
local fmtBool = RHM_DiagnosticTool._fmtBool
local clamp = RHM_DiagnosticTool._clamp
local function formatParamReadout(...)
    return RHM_DiagnosticTool._formatParamReadout(...)
end

-- ============================================================================
-- LIVE DIAGNOSTIC OVERLAY WINDOW (CONSOLE: rhmDiag / rhmUI)
-- ============================================================================

function RHM_DiagnosticTool:ensureOverlay()
    if g_currentMission == nil or not g_currentMission.getIsClient or not g_currentMission:getIsClient() then
        return nil
    end
    if self.pixelOverlay == nil then
        self.pixelOverlay = Overlay.new("dataS/menu/base/graph_pixel.png", 0, 0, 1, 1)
        self.pixelOverlay:setUVs({0, 0, 0, 1, 1, 0, 1, 1})
    end
    return self.pixelOverlay
end

function RHM_DiagnosticTool:drawRect(x, y, w, h, color)
    local ov = self:ensureOverlay()
    if not ov or w <= 0 or h <= 0 then return end
    ov:setPosition(x, y)
    ov:setDimension(w, h)
    ov:setColor(color[1], color[2], color[3], color[4] or 1.0)
    ov:render()
end

function RHM_DiagnosticTool:drawBorderedBox(x, y, w, h, bgCol, brdCol, pxX, pxY)
    self:drawRect(x, y, w, h, bgCol)
    if brdCol then
        local bw = pxX or 0.001
        local bh = pxY or 0.0015
        self:drawRect(x, y + h - bh, w, bh, brdCol)
        self:drawRect(x, y, w, bh, brdCol)
        self:drawRect(x, y, bw, h, brdCol)
        self:drawRect(x + w - bw, y, bw, h, brdCol)
    end
end

function RHM_DiagnosticTool:drawProgressBar(x, y, w, h, ratio, fillCol, pxX, pxY)
    self:drawBorderedBox(x, y, w, h, COL.bgBar, COL.borderCard, pxX, pxY)
    local cl = clamp(ratio or 0, 0, 1)
    if cl > 0.005 then
        local padX = (pxX or 0.001)
        local padY = (pxY or 0.0015)
        self:drawRect(x + padX, y + padY, math.max(0, (w - padX * 2) * cl), math.max(0, h - padY * 2), fillCol)
    end
end

function RHM_DiagnosticTool:isPointIn(px, py, x, y, w, h)
    return px >= x and px <= (x + w) and py >= y and py <= (y + h)
end

function RHM_DiagnosticTool:addButton(id, x, y, w, h, label, bgCol, textCol, onClick)
    local cursorVis = g_inputBinding and g_inputBinding.getShowMouseCursor and g_inputBinding:getShowMouseCursor()
    local hovered = false
    if cursorVis and g_lastMousePosX and g_lastMousePosY then
        hovered = self:isPointIn(g_lastMousePosX, g_lastMousePosY, x, y, w, h)
    end
    local col = hovered and COL.btnHover or (bgCol or COL.btnBg)
    local pxX = math.max(g_pixelSizeX or (1 / 1920), 1 / 1920)
    local pxY = math.max(g_pixelSizeY or (1 / 1080), 1 / 1080)
    self:drawBorderedBox(x, y, w, h, col, COL.borderMain, pxX, pxY)

    local fh = h * 0.56
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(true)
    setTextColor((textCol or COL.textWhite)[1], (textCol or COL.textWhite)[2], (textCol or COL.textWhite)[3], (textCol or COL.textWhite)[4] or 1)
    renderText(x + w * 0.5, y + (h - fh * 0.72) * 0.5, fh, label)

    table.insert(self.buttons, { id = id, x = x, y = y, w = w, h = h, onClick = onClick })
end

function RHM_DiagnosticTool:drawBadge(x, y, w, h, label, isOk, isWarn)
    local bg = isWarn and COL.yellowBg or (isOk and COL.greenBg or COL.redBg)
    local fg = isWarn and COL.yellow or (isOk and COL.green or COL.red)
    local pxX = math.max(g_pixelSizeX or (1 / 1920), 1 / 1920)
    local pxY = math.max(g_pixelSizeY or (1 / 1080), 1 / 1080)
    self:drawBorderedBox(x, y, w, h, bg, fg, pxX, pxY)
    local fh = h * 0.58
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(true)
    setTextColor(fg[1], fg[2], fg[3], 1.0)
    renderText(x + w * 0.5, y + (h - fh * 0.72) * 0.5, fh, label)
end

function RHM_DiagnosticTool:resolveTargetHarvester(list)
    if not list or #list == 0 then
        return nil, 0
    end
    if self.selectedIndex ~= nil and list[self.selectedIndex] ~= nil then
        return list[self.selectedIndex], self.selectedIndex
    end
    for i, item in ipairs(list) do
        if item.isEntered then
            return item, i
        end
    end
    for i, item in ipairs(list) do
        if item.isActivelyHarvesting or item.cutterWorking or item.isAI or item.isMotorStarted then
            return item, i
        end
    end
    return list[1], 1
end

function RHM_DiagnosticTool:draw()
    if not self.isWindowOpen or not g_currentMission then
        return
    end
    if g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible() then
        return
    end

    resetDiagTextState()

    local pxX = 1 / 1920
    local pxY = 1 / 1080
    local x, y, w, h = self.winX, self.winY, self.winW, self.winH

    self.buttons = {}

    -- Main Window Container
    self:drawBorderedBox(x, y, w, h, COL.bgOuter, COL.borderMain, pxX * 1.5, pxY * 1.5)

    local padX = 10 * pxX
    local headerH = 30 * pxY
    local footerH = 22 * pxY
    local topY = y + h

    -- 1. HEADER BAR
    local hdrY = topY - headerH
    self.headerRect = { x = x, y = hdrY, w = w, h = headerH }
    self:drawBorderedBox(x, hdrY, w, headerH, COL.bgHeader, COL.borderMain, pxX, pxY)

    local titleSize = 14 * pxY
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    local titleStr = string.format("RHM DIAGNOSTICS v%s", tostring(RHM_Api and RHM_Api.VERSION or "1.6.6.0-beta-4"))
    local titleX = x + padX
    local titleW = getTextWidth ~= nil and getTextWidth(titleSize, titleStr) or (#titleStr * titleSize * 0.55)
    renderText(titleX, hdrY + (headerH - titleSize * 0.72) * 0.5, titleSize, titleStr)

    local recStr = self.isPeriodicLoggingEnabled
        and string.format("[REC %.0fs]", self.logIntervalMs * 0.001)
        or "[LIVE]"
    local recCol = self.isPeriodicLoggingEnabled and COL.green or COL.textCyan
    setTextColor(recCol[1], recCol[2], recCol[3], 1)
    renderText(titleX + titleW + 10 * pxX, hdrY + (headerH - titleSize * 0.72) * 0.5, titleSize * 0.9, recStr)

    -- Header Buttons (Right-aligned)
    local list = self.cachedHarvesters or {}
    local cData, cIdx = self:resolveTargetHarvester(list)
    local btnH = 21 * pxY
    local btnY = hdrY + (headerH - btnH) * 0.5
    local curRight = x + w - padX

    local closeW = 26 * pxX
    curRight = curRight - closeW
    self:addButton("close", curRight, btnY, closeW, btnH, "X", COL.btnClose, COL.textWhite, function()
        self.isWindowOpen = false
    end)

    curRight = curRight - 6 * pxX
    local clrW = 40 * pxX
    curRight = curRight - clrW
    self:addButton("clr", curRight, btnY, clrW, btnH, "CLR", COL.btnBg, COL.yellow, function()
        self:clearSessionFile()
    end)

    curRight = curRight - 4 * pxX
    local snapW = 48 * pxX
    curRight = curRight - snapW
    self:addButton("snap", curRight, btnY, snapW, btnH, "SNAP", COL.btnBg, COL.textCyan, function()
        self:printSnapshot(false, true, true)
    end)

    curRight = curRight - 4 * pxX
    local recW = 46 * pxX
    curRight = curRight - recW
    self:addButton("rec", curRight, btnY, recW, btnH, "REC",
        self.isPeriodicLoggingEnabled and COL.btnActive or COL.btnBg,
        self.isPeriodicLoggingEnabled and COL.green or COL.textWhite,
        function()
            self:consoleTogglePeriodicLogging(nil, true)
        end)

    curRight = curRight - 4 * pxX
    local perfW = 50 * pxX
    curRight = curRight - perfW
    self:addButton("perf", curRight, btnY, perfW, btnH, "PERF",
        self.isPerfEnabled and COL.btnActive or COL.btnBg,
        self.isPerfEnabled and COL.green or COL.textWhite,
        function()
            self:consoleTogglePerf(nil)
        end)

    curRight = curRight - 6 * pxX
    local nextW = 24 * pxX
    curRight = curRight - nextW
    self:addButton("next", curRight, btnY, nextW, btnH, ">", COL.btnBg, COL.textWhite, function()
        if #list > 0 then
            local base = (cIdx > 0) and cIdx or 1
            self.selectedIndex = (base % #list) + 1
        end
    end)

    local idxLabelW = 42 * pxX
    curRight = curRight - idxLabelW
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(true)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(curRight + idxLabelW * 0.5, btnY + (btnH - 12 * pxY * 0.72) * 0.5, 12 * pxY,
        string.format("%d/%d", cIdx, #list))

    local prevW = 24 * pxX
    curRight = curRight - prevW
    self:addButton("prev", curRight, btnY, prevW, btnH, "<", COL.btnBg, COL.textWhite, function()
        if #list > 0 then
            local base = (cIdx > 0) and cIdx or 1
            self.selectedIndex = ((base - 2) % #list) + 1
        end
    end)

    -- 2. FOOTER BAR
    self:drawBorderedBox(x, y, w, footerH, COL.bgHeader, COL.borderCard, pxX, pxY)
    local footText = (self.isPerfEnabled and self.lastPerfSummary ~= "" and self.lastPerfSummary)
        or (self.lastSaveStatus ~= "" and self.lastSaveStatus)
        or "Console: rhmDiag | rhmPerf | rhmLogToggle | rhmSnap | rhmDump | MMB: Move"
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(false)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(x + padX, y + 5 * pxY, 10.5 * pxY, footText)

    -- If no harvester found
    if not cData then
        setTextAlignment(RenderText.ALIGN_CENTER)
        setTextBold(true)
        setTextColor(COL.yellow[1], COL.yellow[2], COL.yellow[3], 1)
        renderText(x + w * 0.5, y + h * 0.5, 15 * pxY, "No RHM harvesters detected on map.")
        resetDiagTextState()
        return
    end

    -- Body content geometry (top-down layout)
    local innerX = x + padX
    local innerW = w - padX * 2
    local curTop = hdrY - 6 * pxY
    local txtS = 11.5 * pxY
    local txtM = 12.5 * pxY

    -- IDENTITY STRIP
    local idH = 26 * pxY
    curTop = curTop - idH
    self:drawBorderedBox(innerX, curTop, innerW, idH, COL.bgCard, COL.borderCard, pxX, pxY)
    local driver = cData.isEntered and "PLAYER" or (cData.isAI and "AI" or (cData.isMotorStarted and "RUN" or "IDLE"))
    local carrierTxt = cData.carrierName and (" <- " .. tostring(cData.carrierName)) or ""
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textCyan[1], COL.textCyan[2], COL.textCyan[3], 1)
    renderText(innerX + 8 * pxX, curTop + 7 * pxY, txtM,
        string.format("%s%s", tostring(cData.name), carrierTxt))
    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(innerX + innerW - 8 * pxX, curTop + 7 * pxY, txtS,
        string.format("Type:%s | Tier %d | %s | Prof:%s | Calib:%s",
            tostring(cData.machineType), tonumber(cData.tier) or 1, driver, tostring(cData.profileName), fmtBool(cData.isCalibrated)))

    -- CARD 1: HARVEST GATES
    curTop = curTop - 6 * pxY
    local hasBlockBanner = (cData.blockedReason ~= nil and ((tonumber(cData.engineLoad) or 0) <= 0.5 or not cData.cutterWorking))
    local gateH = hasBlockBanner and (86 * pxY) or (66 * pxY)
    curTop = curTop - gateH
    self:drawBorderedBox(innerX, curTop, innerW, gateH, COL.bgCard, COL.borderCard, pxX, pxY)

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(innerX + 8 * pxX, curTop + gateH - 16 * pxY, txtS, "HARVEST GATES & INTAKE")
    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(innerX + innerW - 8 * pxX, curTop + gateH - 16 * pxY, txtS,
        string.format("SinceCut: %.2fs | ActTime: %.1fs | RawFlow: %.2f kg/s",
            cData.timeSinceCut, cData.harvActiveSec, cData.rawFlowKgS))

    local badgeRowY = curTop + gateH - 42 * pxY
    local badgeH = 20 * pxY
    local badgeGap = 4 * pxX
    local numBadges = 9
    local badgeW = (innerW - 16 * pxX - badgeGap * (numBadges - 1)) / numBadges
    local bx = innerX + 8 * pxX

    local gateBadges = {
        { label = "CombON",  ok = cData.combineOn },
        { label = "Thresh",  ok = cData.isThreshing },
        { label = "CutWork", ok = cData.cutterWorking },
        { label = "Lowered", ok = cData.cutterLowered },
        { label = "CutON",   ok = cData.cutterTurnedOn },
        { label = "Unfold",  ok = not cData.cutterFolded, warn = (cData.cutterFolded and cData.foldAnimTimeStr ~= "--") },
        { label = "Fwd",     ok = not cData.isReversing },
        { label = "NoTurn",  ok = not cData.isHelperTurning },
        { label = "ActHarv", ok = cData.isActivelyHarvesting }
    }
    for i, gb in ipairs(gateBadges) do
        self:drawBadge(bx + (i - 1) * (badgeW + badgeGap), badgeRowY, badgeW, badgeH, gb.label, gb.ok, gb.warn)
    end

    if hasBlockBanner then
        local banY = curTop + 6 * pxY
        local banH = 20 * pxY
        self:drawBorderedBox(innerX + 8 * pxX, banY, innerW - 16 * pxX, banH, COL.redBg, COL.red, pxX, pxY)
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextBold(true)
        setTextColor(COL.red[1], COL.red[2], COL.red[3], 1)
        renderText(innerX + 14 * pxX, banY + 4 * pxY, txtS,
            string.format("GATE BLOCKED BY: %s (foldAnim=%s)", tostring(cData.blockedReason), tostring(cData.foldAnimTimeStr)))
    else
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextBold(false)
        setTextColor(COL.green[1], COL.green[2], COL.green[3], 1)
        renderText(innerX + 8 * pxX, curTop + 6 * pxY, txtS,
            string.format("All active intake gates CLEAR | foldAnim=%s", tostring(cData.foldAnimTimeStr)))
    end

    -- CARD 2: ENGINE, SPEED & CROP PHYSICS (Split 2 Columns)
    curTop = curTop - 6 * pxY
    local physH = 148 * pxY
    curTop = curTop - physH
    local halfGap = 6 * pxX
    local halfW = (innerW - halfGap) * 0.5
    local leftX = innerX
    local rightX = innerX + halfW + halfGap

    -- Left Subcard: Engine & Power Balance
    self:drawBorderedBox(leftX, curTop, halfW, physH, COL.bgCard, COL.borderCard, pxX, pxY)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(leftX + 8 * pxX, curTop + physH - 16 * pxY, txtS, "ENGINE & POWER BALANCE")

    local loadRatio = (tonumber(cData.engineLoad) or 0) / 100.0
    local loadCol = loadRatio > 0.98 and COL.red or (loadRatio > 0.85 and COL.yellow or COL.green)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(leftX + 8 * pxX, curTop + physH - 36 * pxY, txtM,
        string.format("Load: %.0f%% (Tgt %d%%)", tonumber(cData.engineLoad) or 0, tonumber(cData.targetLoadPct) or 90))
    setTextAlignment(RenderText.ALIGN_RIGHT)
    renderText(leftX + halfW - 8 * pxX, curTop + physH - 36 * pxY, txtS,
        string.format("%.0f HP (%s)", tonumber(cData.effHp) or 0, tostring(cData.diffMode)))
    self:drawProgressBar(leftX + 8 * pxX, curTop + physH - 52 * pxY, halfW - 16 * pxX, 11 * pxY, loadRatio, loadCol, pxX, pxY)

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(leftX + 8 * pxX, curTop + physH - 70 * pxY, txtS,
        string.format("Speed: %.1f km/h (Lim: %.1f / Van: %.1f)", tonumber(cData.speedKmh) or 0, tonumber(cData.speedLimit) or 0, tonumber(cData.genLimit) or 0))
    renderText(leftX + 8 * pxX, curTop + physH - 87 * pxY, txtS,
        string.format("Fuel: %.1f L/h   |   Total Demand: %.1f HP", tonumber(cData.fuelUsageLh) or 0, tonumber(cData.pTotal) or 0))

    -- Segmented Power Balance Bar
    local segY = curTop + physH - 104 * pxY
    local segW = halfW - 16 * pxX
    local segH = 10 * pxY
    self:drawBorderedBox(leftX + 8 * pxX, segY, segW, segH, COL.bgBar, COL.borderCard, pxX, pxY)
    local pSum = math.max(1.0, (cData.pBase or 0) + (cData.pHeader or 0) + (cData.pProcess or 0) + (cData.pChopper or 0) + (cData.pSoil or 0))
    if (cData.pTotal or 0) > 0.1 then
        local sx = leftX + 8 * pxX + pxX
        local swTotal = segW - pxX * 2
        local segs = {
            { v = cData.pBase or 0, col = COL.pBase },
            { v = cData.pHeader or 0, col = COL.pHeader },
            { v = cData.pProcess or 0, col = COL.pProcess },
            { v = cData.pChopper or 0, col = COL.pChopper },
            { v = cData.pSoil or 0, col = COL.pSoil }
        }
        for _, sg in ipairs(segs) do
            local sw = swTotal * (sg.v / pSum)
            if sw > pxX then
                self:drawRect(sx, segY + pxY, sw, segH - pxY * 2, sg.col)
                sx = sx + sw
            end
        end
    end

    setTextBold(false)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(leftX + 8 * pxX, curTop + 26 * pxY, txtS * 0.92,
        string.format("Base %.0f | Hdr %.0f | Thresh %.0f | Chop %.0f | Soil %.0f HP",
            tonumber(cData.pBase) or 0, tonumber(cData.pHeader) or 0, tonumber(cData.pProcess) or 0,
            tonumber(cData.pChopper) or 0, tonumber(cData.pSoil) or 0))
    if cData.machineType == "forage" then
        setTextColor(COL.textCyan[1], COL.textCyan[2], COL.textCyan[3], 1)
        renderText(leftX + 8 * pxX, curTop + 9 * pxY, txtS * 0.92,
            string.format("Forage: Feed %.1f | Drum %.1f | Blower %.1f HP",
                tonumber(cData.pForageFeed) or 0, tonumber(cData.pForageDrum) or 0, tonumber(cData.pForageBlower) or 0))
    else
        renderText(leftX + 8 * pxX, curTop + 9 * pxY, txtS * 0.90,
            string.format("Gov: vEq %.1f | Avg %.1f / Stdy %.1f kg/s | k %.1f | Entry:%s",
                tonumber(cData.vEq) or 0, tonumber(cData.avgMassKgS) or 0, tonumber(cData.steadyMassKgS) or 0,
                tonumber(cData.kCrop) or 0, fmtBool(cData.isEntryPhase)))
    end

    -- Right Subcard: Field, Header & Two-Component Energy Model
    self:drawBorderedBox(rightX, curTop, halfW, physH, COL.bgCard, COL.borderCard, pxX, pxY)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(rightX + 8 * pxX, curTop + physH - 16 * pxY, txtS, "FIELD, HEADER & CROP ENERGY")

    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(rightX + 8 * pxX, curTop + physH - 36 * pxY, txtM,
        string.format("Field #%d (%s)  |  Crop: %s",
            tonumber(cData.fieldId) or 0, cData.isContract and "CONTRACT" or "OWNED", tostring(cData.currentCrop)))
    setTextBold(false)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(rightX + 8 * pxX, curTop + physH - 54 * pxY, txtS,
        string.format("Fruit: %s  |  Fill: %s", tostring(cData.fruitName), tostring(cData.fillName)))

    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(rightX + 8 * pxX, curTop + physH - 74 * pxY, txtS,
        string.format("Header: %s (%.1fm [%s, %s])",
            tostring(cData.cutterNames ~= "" and cData.cutterNames or "--"),
            tonumber(cData.cutterWidth) or 0, cData.cutterLowered and "DOWN" or "UP", cData.cutterTurnedOn and "ON" or "OFF"))

    setTextBold(true)
    setTextColor(COL.textCyan[1], COL.textCyan[2], COL.textCyan[3], 1)
    renderText(rightX + 8 * pxX, curTop + physH - 96 * pxY, txtM,
        string.format("E_spec: %.2f HP/(t/h)   |   Yield: %.1f t/ha (yRef %.1f)",
            tonumber(cData.eSpec) or 0, tonumber(cData.actualYield) or 0, tonumber(cData.yRef) or 0))
    setTextColor(COL.green[1], COL.green[2], COL.green[3], 1)
    renderText(rightX + 8 * pxX, curTop + physH - 116 * pxY, txtM,
        string.format("Throughput: %.1f t/h  |  %.0f L/h  |  %.2f ha/h",
            tonumber(cData.tph) or 0, tonumber(cData.lph) or 0, tonumber(cData.haph) or 0))

    -- CARD 2B: GOVERNOR, LOOK-AHEAD & ENTRY TRACE DETECTOR
    curTop = curTop - 6 * pxY
    local govH = 112 * pxY
    curTop = curTop - govH
    self:drawBorderedBox(innerX, curTop, innerW, govH, COL.bgCard, COL.borderCard, pxX, pxY)

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(innerX + 8 * pxX, curTop + govH - 16 * pxY, txtS, "GOVERNOR, LOOK-AHEAD & ENTRY DETECTOR")

    local govAct = tostring(cData.govAction or "IDLE")
    local actCol = COL.textCyan
    if govAct:find("SURGE") or govAct:find("BOG_BRK") then
        actCol = COL.red
    elseif govAct:find("BRK") or govAct:find("DAMP") then
        actCol = COL.yellow
    elseif govAct:find("LOOK_CROP") or govAct:find("ACC") then
        actCol = COL.green
    end
    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextColor(actCol[1], actCol[2], actCol[3], 1)
    renderText(innerX + innerW - 8 * pxX, curTop + govH - 16 * pxY, txtS,
        string.format("Mode: %s | Act: %s", tostring(cData.govModeName or "Predictive"), govAct))

    local motStr = (cData.motorLim == nil and "--")
        or (cData.motorLim == math.huge and "INF")
        or string.format("%.1f", tonumber(cData.motorLim) or 0)
    local smthStr = (cData.smoothedLim == nil and "--")
        or string.format("%.1f", tonumber(cData.smoothedLim) or 0)
    local lookText = (tostring(cData.lookStatus) == "CROP" or tostring(cData.lookStatus) == "CROP_VEH")
        and string.format("%s(%s->%.1f)", tostring(cData.lookStatus), tostring(cData.lookCrop), tonumber(cData.vPred) or 0)
        or tostring(cData.lookStatus or "OFF")

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(false)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(innerX + 8 * pxX, curTop + govH - 33 * pxY, txtS * 0.94,
        string.format("Look: %s | RHM: %.1f | Smth: %s | MotLim: %s | vEq: %.1f",
            lookText, tonumber(cData.calcLimit) or 0, smthStr, motStr, tonumber(cData.vEq) or 0))

    local peakLoad = tonumber(cData.entryPeakLoad) or 0
    local peakCol = (peakLoad >= 98 and COL.red) or ((peakLoad >= 90 and COL.yellow) or COL.green)
    setTextBold(true)
    setTextColor(peakCol[1], peakCol[2], peakCol[3], 1)
    renderText(innerX + 8 * pxX, curTop + govH - 49 * pxY, txtS * 0.94,
        string.format("Last Entry: %.1f km/h -> Peak %.0f%% @ %.1fs (Target %d%%, UnderT %.1fs)",
            tonumber(cData.entrySpd) or 0, peakLoad, tonumber(cData.entryPeakT) or 0,
            tonumber(cData.targetLoadPct) or 90, (tonumber(cData.underloadTimer) or 0) * 0.001))

    setTextBold(false)
    local traceLines = cData.govTraceLines or {}
    if #traceLines == 0 then
        setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
        renderText(innerX + 8 * pxX, curTop + govH - 66 * pxY, txtS * 0.88,
            "Trace: Waiting for crop look-ahead / entry / load transition...")
    else
        local startIdx = math.max(1, #traceLines - 3)
        local rowIdx = 0
        for i = #traceLines, startIdx, -1 do
            local line = traceLines[i]
            local col = COL.textMuted
            if line:find("PEAK") then
                col = COL.red
            elseif line:find("BRAKE") then
                col = COL.yellow
            elseif line:find("LOOK") or line:find("ENTRY") then
                col = COL.textCyan
            elseif line:find("SETTLE") then
                col = COL.green
            end
            setTextColor(col[1], col[2], col[3], 1)
            renderText(innerX + 8 * pxX, curTop + govH - (66 + rowIdx * 13) * pxY, txtS * 0.86, line)
            rowIdx = rowIdx + 1
        end
    end

    -- CARD 3: CONDITIONS, CALIBRATION & SUBSYSTEMS
    curTop = curTop - 6 * pxY
    local calH = 136 * pxY
    curTop = curTop - calH
    self:drawBorderedBox(innerX, curTop, innerW, calH, COL.bgCard, COL.borderCard, pxX, pxY)

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(innerX + 8 * pxX, curTop + calH - 16 * pxY, txtS, "CONDITIONS, WEEDS, CALIBRATION (Shift+K) & SUBSYSTEMS")

    setTextBold(false)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(innerX + 8 * pxX, curTop + calH - 34 * pxY, txtS * 0.92,
        string.format("Moist: %.1f%% [%s] %.1f-%.1f%% (%.2fx, %+.1f/h, %s) | T:%.0fC D:%.2f F:%.2f | Dew:%.0f%% Soil:%.1f%%(+%.0f%%) | Slp:%.1f(%s)",
            tonumber(cData.moisture) or 0, tostring(cData.mMode or "grain"), tonumber(cData.mMinDry) or 0, tonumber(cData.mLimit) or 14,
            cData.mMult, tonumber(cData.moistTrend) or 0, tostring(cData.microTag or "flat"),
            tonumber(cData.ambientTempC) or 18, tonumber(cData.drynessIndex) or 0, tonumber(cData.soilFrost) or 0,
            tonumber(cData.strawWetPct) or 0, tonumber(cData.soilMoistPct) or 18, tonumber(cData.wetSoilBoostPct) or 0,
            tonumber(cData.slopeAngle) or 0, cData.slopeLeveling and "AL" or tostring(cData.slopeSrc or "root")))
    setTextColor((cData.weedPct > 2 and COL.yellow or COL.textWhite)[1], (cData.weedPct > 2 and COL.yellow or COL.textWhite)[2], (cData.weedPct > 2 and COL.yellow or COL.textWhite)[3], 1)
    renderText(innerX + 8 * pxX, curTop + calH - 51 * pxY, txtS * 0.95,
        string.format("Weeds: %.1f%% (Raw %.1f%%, En:%s) -> HdrDrag:+%.1f%% DrumDrag:+%.1f%% | Wear: Cut %.0f%% / Comb %.0f%%",
            tonumber(cData.weedPct) or 0, tonumber(cData.rawWeedPct) or 0, fmtBool(cData.enableWeedLoad),
            tonumber(cData.weedHdrBoostPct) or 0, tonumber(cData.weedDrumBoostPct) or 0,
            tonumber(cData.cutterDmg) or 0, tonumber(cData.combineDmg) or 0))

    -- Active sliders readout
    local curSet = cData.mem and cData.mem.currentSettings
    local pLine1 = {}
    if curSet and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getParamsForMachineType then
        local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(cData.machineType)
        for _, pName in ipairs(activeParams) do
            table.insert(pLine1, formatParamReadout(cData.machineType, pName, curSet[pName]))
        end
    end
    setTextColor(COL.textCyan[1], COL.textCyan[2], COL.textCyan[3], 1)
    renderText(innerX + 8 * pxX, curTop + calH - 70 * pxY, txtS * 0.95,
        string.format("Sliders: %s", (#pLine1 > 0 and table.concat(pLine1, " | ") or "Default")))
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(innerX + 8 * pxX, curTop + calH - 87 * pxY, txtS * 0.95,
        string.format("Straw:%s | Eff:%.0f%% | SetLoss:%.2f%% | ClogRisk:%.2f | RotorExtra:+%.1f%%",
            cData.isSwath and "SWATH" or "CHOPPER", cData.effPct, cData.setLossVal, cData.clogRisk, tonumber(cData.rotorExtraPct) or 0))

    -- Subsystem Diagnostic Pills
    local diagBadgeW = (innerW - 22 * pxX) * 0.5
    local diagBadgeY = curTop + 8 * pxY
    local diagBadgeH = 22 * pxY
    self:drawBadge(innerX + 8 * pxX, diagBadgeY, diagBadgeW, diagBadgeH,
        "SEP: " .. tostring(cData.sepStatus), cData.sepSeverity == 0, cData.sepSeverity == 1)
    self:drawBadge(innerX + 14 * pxX + diagBadgeW, diagBadgeY, diagBadgeW, diagBadgeH,
        "CLN: " .. tostring(cData.clnStatus), cData.clnSeverity == 0, cData.clnSeverity == 1)

    -- CARD 4: LOSSES & CLOGGING (left) + TRIP ODOMETER (right)
    curTop = curTop - 6 * pxY
    local botH = math.max(92 * pxY, curTop - (y + footerH + 6 * pxY))
    curTop = curTop - botH

    -- Left: Losses & Clogging
    self:drawBorderedBox(leftX, curTop, halfW, botH, COL.bgCard, COL.borderCard, pxX, pxY)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(leftX + 8 * pxX, curTop + botH - 16 * pxY, txtS, "LOSSES & CLOGGING")

    local lb = cData.lossBreakdown
    local lossCol = (cData.totalLossPct > 4.0 and COL.red) or (cData.totalLossPct > 1.5 and COL.yellow or COL.green)
    setTextColor(lossCol[1], lossCol[2], lossCol[3], 1)
    renderText(leftX + 8 * pxX, curTop + botH - 34 * pxY, txtM,
        string.format("Loss: %.2f%% (%.1f L) | ClogLoss: +%.2f%%", tonumber(cData.totalLossPct) or 0, tonumber(cData.lossBioL) or 0, tonumber(cData.clogLossPct) or 0))
    setTextBold(false)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    if lb then
        renderText(leftX + 8 * pxX, curTop + botH - 50 * pxY, txtS * 0.90,
            string.format("Spd %.2f | Set %.2f | Mst %.2f | Wear %.2f | Slp %.2f%%",
                lb.speedPct or 0, lb.settingsPct or 0, lb.moisturePct or 0, lb.wearPct or 0, lb.slopePct or 0))
    else
        renderText(leftX + 8 * pxX, curTop + botH - 50 * pxY, txtS * 0.90, "Loss breakdown is server-side.")
    end

    local clogCol = (cData.clogState >= 3 and COL.red) or (cData.clogState >= 1 and COL.yellow or COL.green)
    setTextBold(true)
    setTextColor(clogCol[1], clogCol[2], clogCol[3], 1)
    renderText(leftX + 8 * pxX, curTop + 53 * pxY, txtS * 0.94,
        string.format("Clog: %.1f%% [%s | %s | Drag +%.1f%% | Spd %.2fx]",
            tonumber(cData.clogLevel) or 0, CLOG_STATE_NAMES[cData.clogState] or "?",
            CLOG_CAUSE_NAMES[cData.clogCause] or "NONE", tonumber(cData.clogDragPct) or 0, tonumber(cData.clogSpeedMult) or 1))
    setTextBold(false)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(leftX + 8 * pxX, curTop + 37 * pxY, txtS * 0.88,
        string.format("Cfg: %s | %s | AI:Immune | Slow:%s",
            cData.clogModeName, cData.clogSensName, fmtBool(cData.clogAutoSlow)))
    renderText(leftX + 8 * pxX, curTop + 22 * pxY, txtS * 0.88,
        string.format("Tmr: CD %.1fs | Rev:%s(%.0f%%) | ManClr:%.0f%%",
            tonumber(cData.clogReingestCD) or 0,
            fmtBool(cData.isClogRev), tonumber(cData.clogRevProg) or 0,
            tonumber(cData.clogManProg) or 0))
    self:drawProgressBar(leftX + 8 * pxX, curTop + 7 * pxY, halfW - 16 * pxX, 10 * pxY, (cData.clogLevel or 0) / 100.0, clogCol, pxX, pxY)

    -- Right: Trip Odometer & Active Physics Config
    self:drawBorderedBox(rightX, curTop, halfW, botH, COL.bgCard, COL.borderCard, pxX, pxY)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(rightX + 8 * pxX, curTop + botH - 16 * pxY, txtS, "MACHINE TRIP ODOMETER & PHYSICS FLAGS")

    if cData.trip then
        local t = cData.trip
        local tMass = (t.harvestedMassKg and t.harvestedMassKg > 0) and (t.harvestedMassKg * 0.001) or 0
        local yieldTha = (t.harvestedAreaHa and t.harvestedAreaHa > 0.001) and (tMass / t.harvestedAreaHa) or 0
        setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
        renderText(rightX + 8 * pxX, curTop + botH - 34 * pxY, txtM,
            string.format("Field #%d | Harv: %.0f L (%.2f t) | Rank: %s",
                tonumber(t.fieldId) or 0, tonumber(t.harvestedLiters) or 0, tonumber(tMass) or 0, tostring(t.efficiencyRank or "A")))
        setTextBold(false)
        renderText(rightX + 8 * pxX, curTop + botH - 51 * pxY, txtS * 0.94,
            string.format("Area: %.2f ha | AvgYield: %.1f t/ha | Dur: %.0f s", tonumber(t.harvestedAreaHa) or 0, tonumber(yieldTha) or 0, tonumber(t.sessionDuration) or 0))
        renderText(rightX + 8 * pxX, curTop + 36 * pxY, txtS * 0.92,
            string.format("Fuel: %.1f L | Active: %s | Boost: +%d%% | LossDiff: %s(%.2fx)",
                tonumber(t.fuelUsedL) or 0, fmtBool(t.isActive), tonumber(cData.powerBoostPct) or 0, cData.lossDiffMode, tonumber(cData.lossMult) or 1))
        setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
        renderText(rightX + 8 * pxX, curTop + 14 * pxY, txtS * 0.88,
            string.format("Flags: Spd:%s Wear:%s Slp:%s Weed:%s Mst:%s Indep:%s AI:%s",
                fmtBool(cData.enableSpeedLimit), fmtBool(cData.enableWearLoss), fmtBool(cData.enableSlopeLoss),
                fmtBool(cData.enableWeedLoad), fmtBool(cData.enableMoisture), fmtBool(cData.enableIndepLaunch), cData.aiTuningName))
    else
        setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
        renderText(rightX + 8 * pxX, curTop + botH - 40 * pxY, txtS, "No active trip data yet.")
        renderText(rightX + 8 * pxX, curTop + 14 * pxY, txtS * 0.88,
            string.format("Flags: Spd:%s Wear:%s Slp:%s Weed:%s Mst:%s Indep:%s AI:%s",
                fmtBool(cData.enableSpeedLimit), fmtBool(cData.enableWearLoss), fmtBool(cData.enableSlopeLoss),
                fmtBool(cData.enableWeedLoad), fmtBool(cData.enableMoisture), fmtBool(cData.enableIndepLaunch), cData.aiTuningName))
    end

    resetDiagTextState()
end

function RHM_DiagnosticTool:mouseEvent(posX, posY, isDown, isUp, button)
    if not self.isWindowOpen then
        self.isDragging = false
        return false
    end
    if g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible() then
        return false
    end

    local isMMB = (button == 3) or (Input and button == Input.MOUSE_BUTTON_MIDDLE)
    if isDown and isMMB then
        if g_realisticHarvestManager and g_realisticHarvestManager.toggleMouseCursor then
            g_realisticHarvestManager:toggleMouseCursor()
            return true
        end
    end

    local isLMB = (button == 1) or (Input and button == Input.MOUSE_BUTTON_LEFT)
    if not isLMB and not self.isDragging then
        return false
    end

    if isDown and isLMB then
        -- Check interactive buttons first
        for _, btn in ipairs(self.buttons) do
            if self:isPointIn(posX, posY, btn.x, btn.y, btn.w, btn.h) then
                if btn.onClick then
                    btn.onClick()
                end
                return true
            end
        end

        -- Check header drag area
        if self.headerRect and self:isPointIn(posX, posY, self.headerRect.x, self.headerRect.y, self.headerRect.w, self.headerRect.h) then
            self.isDragging = true
            self.dragStartX = posX
            self.dragStartY = posY
            self.dragInitX = self.winX
            self.dragInitY = self.winY
            return true
        end

        -- Consume clicks inside window so vehicle implements aren't triggered
        if self:isPointIn(posX, posY, self.winX, self.winY, self.winW, self.winH) then
            return true
        end
    end

    if self.isDragging and not isUp then
        local dx = posX - self.dragStartX
        local dy = posY - self.dragStartY
        self.winX = clamp(self.dragInitX + dx, 0.005, 1.0 - self.winW - 0.005)
        self.winY = clamp(self.dragInitY + dy, 0.005, 1.0 - self.winH - 0.005)
        return true
    end

    if self.isDragging and isUp then
        self.isDragging = false
        return true
    end

    return false
end
