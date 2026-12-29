-- EN: On-foot manual blockage clearing HUD and cab feeder-reverse progress indicator.
--     Reuses RH_UIWidgets (9-slice chassis, slice rendering, unified text state reset).
-- UA: HUD ручного прочищення забиття пішки та індикатор реверсу похилої камери у кабіні.
--     Перевикористовує RH_UIWidgets (9-slice корпус, рендер спрайтів, скидання стану тексту).

RH_ClogClearHUD = {}
local RH_ClogClearHUD_mt = Class(RH_ClogClearHUD)

local ATLAS_SIZE = RH_UIWidgets.ATLAS_SIZE_1024
local renderSlice = RH_UIWidgets.renderSlice
local tr = RH_UIWidgets.tr

function RH_ClogClearHUD.new(manager)
    local self = setmetatable({}, RH_ClogClearHUD_mt)
    self.manager = manager
    self.blockedCombines = {} -- Event-driven registry of combines currently in clogState == 3
    self.nearbyBlockedCombine = nil
    self.isHoldingClearClog = false
    self._clogProximityTimer = 250
    self._activeManualClearSample = nil
    self._clearClogEventId = nil
    self._lastClearClogPromptVisible = false
    self._cabReverseActive = false
    self._cabReverseStartLevel = 0
    self._cabReverseVeh = nil
    self.clearIndicatorOverlay = nil
    self.pixelOverlay = nil
    self.clearIndicatorUVs = nil
    return self
end

function RH_ClogClearHUD:delete()
    self:stopManualClearSample()
    self.blockedCombines = {}
    self.nearbyBlockedCombine = nil
    if self.clearIndicatorOverlay then
        self.clearIndicatorOverlay:delete()
        self.clearIndicatorOverlay = nil
    end
    if self.pixelOverlay then
        self.pixelOverlay:delete()
        self.pixelOverlay = nil
    end
    self.clearIndicatorUVs = nil
end

function RH_ClogClearHUD:drawRect(x, y, w, h, color)
    RH_UIWidgets.drawRect(self.pixelOverlay, x, y, w, h, color)
end

function RH_ClogClearHUD:setClearClogEventId(eventId)
    self._clearClogEventId = eventId
    self._lastClearClogPromptVisible = false
end

function RH_ClogClearHUD:setClearClogPromptVisible(visible)
    local isVis = (visible == true)
    if self._clearClogEventId and g_inputBinding and g_inputBinding.setActionEventTextVisibility
        and self._lastClearClogPromptVisible ~= isVis then
        self._lastClearClogPromptVisible = isVis
        if RH_DiagnosticTool and RH_DiagnosticTool.isPerfEnabled == true then
            RH_DiagnosticTool.perfCount("actionVis", 1)
        end
        g_inputBinding:setActionEventTextVisibility(self._clearClogEventId, isVis)
    end
end

function RH_ClogClearHUD:stopManualClearSample()
    local s = self._activeManualClearSample
    if s ~= nil and g_soundManager then
        if g_soundManager.getIsSamplePlaying == nil or g_soundManager:getIsSamplePlaying(s) then
            g_soundManager:stopSample(s)
        end
    end
    self._activeManualClearSample = nil
end

function RH_ClogClearHUD:onGlobalActionClearClog(actionName, inputValue, callbackState, isAnalog)
    self.isHoldingClearClog = (inputValue or 0) > 0
end

function RH_ClogClearHUD:setCombineBlocked(vehicle, isBlocked)
    if vehicle == nil then
        return
    end
    self.blockedCombines = self.blockedCombines or {}
    if isBlocked == true then
        self.blockedCombines[vehicle] = true
        if self.nearbyBlockedCombine == nil then
            self._clogProximityTimer = 250
        end
    else
        self.blockedCombines[vehicle] = nil
        if self.nearbyBlockedCombine == vehicle then
            self.nearbyBlockedCombine = nil
            self:setClearClogPromptVisible(false)
        end
    end
end

function RH_ClogClearHUD:findNearbyBlockedCombine()
    if self.blockedCombines == nil or next(self.blockedCombines) == nil then
        return nil
    end

    local player = g_localPlayer or (g_currentMission and g_currentMission.player)
    local px, _, pz = nil, nil, nil
    if player and player.getPosition then
        px, _, pz = player:getPosition()
    elseif player and player.rootNode and entityExists(player.rootNode) then
        px, _, pz = getWorldTranslation(player.rootNode)
    end
    if px == nil then return nil end

    local bestVehicle = nil
    local bestDistSq = 18.0 -- ~4.25m proximity around header/feederhouse
    for v, _ in pairs(self.blockedCombines) do
        local spec = v and v.spec_rh_Combine
        if v == nil or v.isDeleted or not spec or spec.isRhCombine ~= true or not spec.data or spec.data.clogState ~= 3 then
            self.blockedCombines[v] = nil
        else
            local refNode = v.rootNode or (v.components and v.components[1] and v.components[1].node)
            local offZ = 2.4
            if spec.currentCutter and spec.currentCutter.rootNode and entityExists(spec.currentCutter.rootNode) then
                refNode = spec.currentCutter.rootNode
                offZ = 0.0
            end
            if refNode and entityExists(refNode) then
                local tx, _, tz = localToWorld(refNode, 0, 0, offZ)
                local dx = px - tx
                local dz = pz - tz
                local dSq = dx * dx + dz * dz
                if dSq <= bestDistSq then
                    bestDistSq = dSq
                    bestVehicle = v
                end
            end
        end
    end
    return bestVehicle
end

function RH_ClogClearHUD:resetOnFootState()
    self.nearbyBlockedCombine = nil
    self._clogProximityTimer = 250
    self.isHoldingClearClog = false
    self:setClearClogPromptVisible(false)
    self:stopManualClearSample()
end

function RH_ClogClearHUD:updateOnFootClogClearing(dt)
    if self.blockedCombines == nil or next(self.blockedCombines) == nil then
        self.nearbyBlockedCombine = nil
        self.isHoldingClearClog = false
        self:setClearClogPromptVisible(false)
        self:stopManualClearSample()
        return
    end

    self._clogProximityTimer = (self._clogProximityTimer or 250) + (dt or 0)
    if self._clogProximityTimer >= 250 then
        self._clogProximityTimer = 0
        if RH_DiagnosticTool and RH_DiagnosticTool.isPerfEnabled == true then
            RH_DiagnosticTool.perfCount("nearbyScan", 1)
        end
        self.nearbyBlockedCombine = self:findNearbyBlockedCombine()
    end

    local target = self.nearbyBlockedCombine
    local hasTarget = (target ~= nil and target.spec_rh_Combine ~= nil and target.spec_rh_Combine.cloggingSystem ~= nil)

    self:setClearClogPromptVisible(hasTarget)

    if not hasTarget then
        self.isHoldingClearClog = false
        self:stopManualClearSample()
        return
    end

    local spec = target.spec_rh_Combine
    local sys = spec.cloggingSystem
    local completed = sys:processManualClearTick(target, dt or 0, self.isHoldingClearClog == true)
    local mgr = self.manager

    -- Play manual clearing acoustic feedback while player actively clears
    if spec.samples and spec.samples.manualClear and g_soundManager then
        local vol = (mgr and mgr.settings and tonumber(mgr.settings.soundVolume)) or 1.0
        if self.isHoldingClearClog and vol > 0.01 then
            if self._activeManualClearSample ~= spec.samples.manualClear then
                self:stopManualClearSample()
            end
            if not (g_soundManager.getIsSamplePlaying and g_soundManager:getIsSamplePlaying(spec.samples.manualClear)) then
                RH_Combine.applySampleVolume(spec.samples.manualClear, vol, 1.0, true)
                g_soundManager:playSample(spec.samples.manualClear)
            else
                RH_Combine.applySampleVolume(spec.samples.manualClear, vol, 1.0, false)
            end
            self._activeManualClearSample = spec.samples.manualClear
        else
            if g_soundManager.getIsSamplePlaying and g_soundManager:getIsSamplePlaying(spec.samples.manualClear) then
                g_soundManager:stopSample(spec.samples.manualClear)
            end
            if self._activeManualClearSample == spec.samples.manualClear then
                self._activeManualClearSample = nil
            end
        end
    end

    if completed then
        self.isHoldingClearClog = false
        self.nearbyBlockedCombine = nil
        self:stopManualClearSample()
        if spec.samples and spec.samples.manualClear and g_soundManager then
            g_soundManager:stopSample(spec.samples.manualClear)
        end
        if g_server ~= nil then
            sys:clearBlockage(target)
            RH_Combine.syncCloggingData(target, spec)
            if RH_Combine and RH_Combine.raiseDataDirty then
                RH_Combine.raiseDataDirty(target)
            end
        elseif g_client and g_client:getServerConnection() then
            g_client:getServerConnection():sendEvent(RH_ClogActionEvent.new(target, RH_ClogActionEvent.ACTION_MANUAL_CLEAR_COMPLETE, true))
        end
        if g_currentMission and g_currentMission.showBlinkingWarning then
            g_currentMission:showBlinkingWarning(tr("rh_clog_cleared_msg", "Feeder cleared!"), 2000)
        end
    end
end

function RH_ClogClearHUD:initOverlay()
    local modDir = self.manager and self.manager.modDirectory
    if self.clearIndicatorOverlay ~= nil or not modDir then
        return
    end

    local atlasPath = Utils.getFilename("textures/rh_atlas.png", modDir)
    self.clearIndicatorOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
    self.pixelOverlay = Overlay.new("dataS/menu/base/graph_pixel.png", 0, 0, 1, 1)
    local uvs = RH_UIWidgets.createChassisUVs()
    uvs.iconSlot        = GuiUtils.getUVs({860, 784,  44,  44}, ATLAS_SIZE)
    uvs.iconRotor       = GuiUtils.getUVs({  0, 128, 128, 128}, ATLAS_SIZE)
    uvs.pillStatusAlert = GuiUtils.getUVs({180, 668,  79,  21}, ATLAS_SIZE)
    uvs.pillStatusOpt   = GuiUtils.getUVs({  4, 668,  79,  21}, ATLAS_SIZE)
    uvs.pillValue       = GuiUtils.getUVs({268, 668, 110,  21}, ATLAS_SIZE)
    uvs.sliderTrackWide = GuiUtils.getUVs({292, 624, 361,  10}, ATLAS_SIZE)
    self.clearIndicatorUVs = uvs
end

function RH_ClogClearHUD:renderClearIndicatorBox(boxYNorm, promptText, subLine, statusLbl, isClearing, prog)
    if self.clearIndicatorOverlay == nil or self.pixelOverlay == nil then
        self:initOverlay()
    end
    local overlay = self.clearIndicatorOverlay
    local uvs = self.clearIndicatorUVs
    if overlay == nil or uvs == nil then
        return
    end

    RH_UIWidgets.resetTextState()

    prog = math.max(0.0, math.min(1.0, prog or 0.0))

    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local uiScale = (g_gameSettings and g_gameSettings.getValue and g_gameSettings:getValue("uiScale")) or 1.0
    uiScale = math.max(0.65, math.min(1.35, uiScale))

    local pxW = 1.0 / screenW
    local pxH = 1.0 / screenH
    local refScale = (screenH / 1080.0) * uiScale

    local boxW = math.floor(468.0 * refScale + 0.5) * pxW
    local boxH = math.floor(80.0 * refScale + 0.5) * pxH
    local boxX = math.floor((0.5 - boxW * 0.5) * screenW + 0.5) * pxW
    local boxY = math.floor((boxYNorm or 0.185) * screenH + 0.5) * pxH

    -- 1. Rugged tablet mini-chassis (9-slice preserving crisp 12px bezel)
    local cW = math.min(math.floor(12.0 * refScale + 0.5) * pxW, boxW * 0.35)
    local cH = math.min(math.floor(12.0 * refScale + 0.5) * pxH, boxH * 0.45)
    RH_UIWidgets.drawChassis9Slice(overlay, uvs, boxX, boxY, boxW, boxH, cW, cH, 0.96)

    local padX = math.floor(16.0 * refScale + 0.5) * pxW
    local padY = math.floor(14.0 * refScale + 0.5) * pxH

    -- 2. Left recessed icon slot + tinted rotor/cutter glyph
    local slotPx = math.floor(48.0 * refScale + 0.5)
    local slotW = slotPx * pxW
    local slotH = slotPx * pxH
    local slotX = boxX + padX
    local slotY = boxY + math.floor((boxH - slotH) * 0.5 * screenH + 0.5) * pxH
    renderSlice(overlay, slotX, slotY, slotW, slotH, uvs.iconSlot, 1.0, 1.0, 1.0, 1.0)

    local iconPx = math.floor(30.0 * refScale + 0.5)
    local iconW = iconPx * pxW
    local iconH = iconPx * pxH
    local iconX = slotX + math.floor((slotW - iconW) * 0.5 * screenW + 0.5) * pxW
    local iconY = slotY + math.floor((slotH - iconH) * 0.5 * screenH + 0.5) * pxH
    local iconCol = isClearing and RH_UITheme.FILL.lime or RH_UITheme.FILL.amber
    renderSlice(overlay, iconX, iconY, iconW, iconH, uvs.iconRotor, iconCol[1], iconCol[2], iconCol[3], 1.0)

    local contentLeft = slotX + slotW + math.floor(12.0 * refScale + 0.5) * pxW
    local contentRight = boxX + boxW - padX

    -- 3. Top-right tablet status badge
    local statusW = math.floor(76.0 * refScale + 0.5) * pxW
    local statusH = math.floor(20.0 * refScale + 0.5) * pxH
    local statusX = contentRight - statusW
    local statusY = boxY + boxH - padY - statusH
    local statusUV = isClearing and uvs.pillStatusOpt or uvs.pillStatusAlert
    renderSlice(overlay, statusX, statusY, statusW, statusH, statusUV, 1.0, 1.0, 1.0, 1.0)

    local statusFont = 9.5 * refScale * pxH
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(true)
    if isClearing then
        setTextColor(0.56, 0.78, 0.04, 1.0)
    else
        setTextColor(0.95, 0.32, 0.32, 1.0)
    end
    renderText(statusX + statusW * 0.5, statusY + (statusH - statusFont * 0.72) * 0.5, statusFont, string.upper(statusLbl))

    -- 4. Prompt title & machine/cause subtitle
    local titleFont = 11.5 * refScale * pxH
    local subFont = 9.5 * refScale * pxH
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(0.96, 0.97, 0.98, 1.0)
    renderText(contentLeft, statusY + statusH * 0.42, titleFont, promptText)

    if string.len(subLine) > 42 then
        subLine = RH_UIWidgets.utf8Truncate(subLine, 42)
    end
    setTextBold(false)
    setTextColor(0.62, 0.65, 0.69, 1.0)
    renderText(contentLeft, statusY - subFont * 0.85, subFont, subLine)

    -- 5. Bottom row: tablet recessed slider track + lime fill + value pill readout
    local valW = math.floor(60.0 * refScale + 0.5) * pxW
    local valH = math.floor(19.0 * refScale + 0.5) * pxH
    local valX = contentRight - valW
    local valY = boxY + padY
    renderSlice(overlay, valX, valY, valW, valH, uvs.pillValue, 1.0, 1.0, 1.0, 1.0)

    local valFont = 10.5 * refScale * pxH
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(true)
    if isClearing then
        setTextColor(0.10, 0.22, 0.02, 1.0)
    else
        setTextColor(0.08, 0.09, 0.10, 1.0)
    end
    renderText(valX + valW * 0.5, valY + (valH - valFont * 0.72) * 0.5, valFont, string.format("%d%%", math.floor(prog * 100.0 + 0.5)))

    local trackW = (valX - math.floor(8.0 * refScale + 0.5) * pxW) - contentLeft
    local trackH = math.floor(10.0 * refScale + 0.5) * pxH
    local trackY = valY + math.floor((valH - trackH) * 0.5 * screenH + 0.5) * pxH
    if trackW > 12 * pxW then
        renderSlice(overlay, contentLeft, trackY, trackW, trackH, uvs.sliderTrackWide, 1.0, 1.0, 1.0, 1.0)

        local fillPadX = math.floor(1.0 * refScale + 0.5) * pxW
        local fillPadY = math.floor(1.0 * refScale + 0.5) * pxH
        local maxFillW = math.max(0, trackW - fillPadX * 2.0)
        local fillW = maxFillW * prog
        if fillW >= 1.0 * pxW then
            local fillH = math.max(2 * pxH, trackH - fillPadY * 2.0)
            local fillY = trackY + fillPadY
            local fillCol = isClearing and RH_UITheme.FILL.lime or RH_UITheme.FILL.amber
            RH_UIWidgets.drawCapsuleBar(self, contentLeft + fillPadX, fillY, fillW, fillH, fillCol, true, true)
        end
    end

    RH_UIWidgets.resetTextState()
end

function RH_ClogClearHUD:drawManualClearIndicator(combine)
    local spec = combine and combine.spec_rh_Combine
    local sys = spec and spec.cloggingSystem
    if sys == nil then
        return
    end

    local prog = math.max(0.0, math.min(1.0, sys.manualClearProgress or 0.0))
    local isClearing = prog > 0.01
    local statusLbl = isClearing and tr("rh_hud_clog_clear", "CLEAR") or tr("rh_hud_clog_jam", "CLOG")
    local promptText = tr("rh_clog_onfoot_prompt", "Hold RShift+C to clear feeder")
    local combineName = (combine.getFullName and combine:getFullName()) or "Combine"
    local causeStr = (RH_CloggingSystem and RH_CloggingSystem.getCauseText and RH_CloggingSystem.getCauseText(sys.clogCause)) or ""
    local subLine = (causeStr ~= "" and string.format("%s  -  %s", combineName, causeStr)) or combineName

    self:renderClearIndicatorBox(0.185, promptText, subLine, statusLbl, isClearing, prog)
end

function RH_ClogClearHUD:drawCabReverseIndicator(combine)
    local mgr = self.manager
    if not combine or not combine.spec_rh_Combine then
        self._cabReverseActive = false
        return
    end
    if mgr and mgr.settings and mgr.settings.cloggingMode == 1 then
        self._cabReverseActive = false
        return
    end
    if not (RH_Combine and RH_Combine.isLocalPlayerEntered and RH_Combine.isLocalPlayerEntered(combine)) then
        self._cabReverseActive = false
        return
    end

    local spec = combine.spec_rh_Combine
    local data = spec.data
    if not data then
        self._cabReverseActive = false
        return
    end

    local cLevel = data.clogLevel or 0
    local cState = data.clogState or 0
    local cCause = data.clogCause or 0
    local spd = (combine.getLastSpeed and combine:getLastSpeed()) or 0
    local canRevMotion = (RH_Combine and RH_Combine.canReverseFeederMotion and RH_Combine.canReverseFeederMotion(combine)) or (spd < 1.2)
    local isReversing = (cLevel > 0) and (
        (data.isClogReversing == true)
        or (spec.isHoldingReverseFeeder == true and canRevMotion)
    )

    if not isReversing and cState < 2 then
        self._cabReverseActive = false
        return
    end
    if not isReversing and cState == 2 and not canRevMotion then
        self._cabReverseActive = false
        return
    end

    local isRealistic = mgr and mgr.settings and mgr.settings.cloggingMode == 3
    local prog
    local promptText
    local statusLbl

    if isReversing then
        if self._cabReverseVeh ~= combine or not self._cabReverseActive or cLevel > (self._cabReverseStartLevel or 0) then
            self._cabReverseStartLevel = math.max(10.0, cLevel)
            self._cabReverseVeh = combine
        end
        self._cabReverseActive = true
        local startLvl = self._cabReverseStartLevel or 100.0
        local denom = math.max(1.0, startLvl - 4.0)
        prog = math.max(0.0, math.min(1.0, (startLvl - cLevel) / denom))
        promptText = tr("rh_clog_reversing_title", "Reversing feeder...")
        statusLbl = tr("rh_hud_clog_clear", "CLEAR")
    else
        self._cabReverseActive = false
        if cState == 3 and isRealistic then
            promptText = tr("rh_clog_onfoot_prompt", "Hold RShift+C to clear feeder")
            statusLbl = tr("rh_hud_clog_jam", "CLOG")
        else
            promptText = tr("rh_clog_cab_prompt", "Hold RShift+B to reverse feeder")
            statusLbl = (cState == 3) and tr("rh_hud_clog_jam", "CLOG") or tr("rh_hud_clog_slip", "SLIP")
        end
        prog = math.max(0.0, math.min(1.0, (100.0 - cLevel) / 96.0))
    end

    local combineName = (combine.getFullName and combine:getFullName()) or "Combine"
    local causeStr = (RH_CloggingSystem and RH_CloggingSystem.getCauseText and RH_CloggingSystem.getCauseText(cCause)) or ""
    local subLine = (causeStr ~= "" and string.format("%s  -  %s (%.0f%%)", combineName, causeStr, cLevel))
        or string.format("%s (%.0f%%)", combineName, cLevel)

    local boxYNorm = (mgr and mgr.calibrationGUI and mgr.calibrationGUI.isOpen) and 0.095 or 0.185
    self:renderClearIndicatorBox(boxYNorm, promptText, subLine, statusLbl, isReversing, prog)
end

function RH_ClogClearHUD:draw(lastActiveCombine)
    if self.nearbyBlockedCombine then
        self:drawManualClearIndicator(self.nearbyBlockedCombine)
    end
    if lastActiveCombine then
        self:drawCabReverseIndicator(lastActiveCombine)
    end
end
