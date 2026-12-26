-- EN: Dynamic HUD docking, F1 help-box height tracking, and auxiliary HUD layout hooks for RHMDraggableHUD.
-- UA: Динамічний докінг HUD, відстеження висоти довідки F1 та хуки компонування для RHMDraggableHUD.

local HUD_HEADER_HEIGHT_BASE = 0.0205
local HUD_BODY_HEIGHT_COMPACT = 0.042
local HUD_BODY_HEIGHT_EXPANDED = 0.082
local rhm_currentDrawFrame = 0
local rhm_hooksInitialized = false
local rhm_activeInputHelpDisplay = nil
local rhm_extraPrintCountThisFrame = 0
local rhm_lastExtraPrintCount = 0

function RHMDraggableHUD.getCurrentDrawFrame()
    return rhm_currentDrawFrame
end

local function rhm_wrapHudExtension(ext)
    if not ext or ext.rhm_drawHooked then return end
    if ext.draw then
        local origDraw = ext.draw
        ext.draw = function(eSelf, ihd, pX, pY)
            local outY = origDraw(eSelf, ihd, pX, pY)
            local bY = (eSelf.backgroundBottom and eSelf.backgroundBottom.y) or outY or (pY - (eSelf.getHeight and eSelf:getHeight() or 0.05))
            local bX = (eSelf.backgroundBottom and eSelf.backgroundBottom.x) or pX
            local bW = eSelf.displayWidth
            local targetIhd = ihd or rhm_activeInputHelpDisplay
            if targetIhd and bY and bY > 0.01 and bY < 0.99 then
                if not targetIhd.rhm_frameHelpMinY or bY < targetIhd.rhm_frameHelpMinY then
                    targetIhd.rhm_frameHelpMinY = bY
                end
                if not targetIhd.rhm_baseHelpBottomY or bY < targetIhd.rhm_baseHelpBottomY then
                    targetIhd.rhm_baseHelpBottomY = bY
                end
                targetIhd.rhm_lastHelpBottomY = bY
                targetIhd.rhm_lastHelpFrame = rhm_currentDrawFrame
            end
            if targetIhd and bX and bX > 0.001 and bX < 0.5 then
                targetIhd.rhm_lastDrawX = bX
            end
            if targetIhd and bW and bW > 0.05 and bW < 0.8 then
                targetIhd.rhm_lastDrawWidth = bW
            end
            eSelf.rhm_lastBottomY = bY
            eSelf.rhm_lastBottomX = bX
            eSelf.rhm_lastWidth = bW
            eSelf.rhm_lastDrawFrame = rhm_currentDrawFrame
            return outY
        end
    end
    if ext.backgroundBottom and ext.backgroundBottom.render and not ext.backgroundBottom.rhm_renderHooked then
        local origRender = ext.backgroundBottom.render
        ext.backgroundBottom.render = function(bSelf, ...)
            local res = origRender(bSelf, ...)
            local bY = bSelf.y
            local bX = bSelf.x
            local bW = ext.displayWidth or bSelf.width
            if bY and bY > 0.01 and bY < 0.99 then
                ext.rhm_lastBottomY = bY
                ext.rhm_lastBottomX = bX
                ext.rhm_lastWidth = bW
                ext.rhm_lastDrawFrame = rhm_currentDrawFrame
                local targetIhd = rhm_activeInputHelpDisplay
                if targetIhd then
                    if not targetIhd.rhm_frameHelpMinY or bY < targetIhd.rhm_frameHelpMinY then
                        targetIhd.rhm_frameHelpMinY = bY
                    end
                    if not targetIhd.rhm_baseHelpBottomY or bY < targetIhd.rhm_baseHelpBottomY then
                        targetIhd.rhm_baseHelpBottomY = bY
                    end
                    targetIhd.rhm_lastHelpBottomY = bY
                    targetIhd.rhm_lastHelpFrame = rhm_currentDrawFrame
                end
            end
            return res
        end
        ext.backgroundBottom.rhm_renderHooked = true
    end
    ext.rhm_drawHooked = true
end

function RHMDraggableHUD.initHudHooks()
    -- Prepend to Mission00.draw / FSBaseMission.draw to increment frame counter and intercept extra print texts
    local function rhm_onPreDraw(mission)
        rhm_currentDrawFrame = rhm_currentDrawFrame + 1
        if mission and not mission.rhm_extraPrintHooked and mission.addExtraPrintText then
            mission.rhm_extraPrintHooked = true
            local origAddExtra = mission.addExtraPrintText
            mission.addExtraPrintText = function(mSelf, text, ...)
                rhm_extraPrintCountThisFrame = rhm_extraPrintCountThisFrame + 1
                return origAddExtra(mSelf, text, ...)
            end
        end
        rhm_lastExtraPrintCount = rhm_extraPrintCountThisFrame
        rhm_extraPrintCountThisFrame = 0
    end

    if not RHMDraggableHUD.mission00Hooked then
        if FSBaseMission and FSBaseMission.draw then
            RHMDraggableHUD.mission00Hooked = true
            FSBaseMission.draw = Utils.prependedFunction(FSBaseMission.draw, rhm_onPreDraw)
        elseif Mission00 and Mission00.draw then
            RHMDraggableHUD.mission00Hooked = true
            Mission00.draw = Utils.prependedFunction(Mission00.draw, rhm_onPreDraw)
        end
    end

    -- Hook auxiliary combine telemetry HUD extension for dynamic docking
    local rootEnv = _G or (type(getfenv) == "function" and getfenv(0))
    local pfEnv = rootEnv and rootEnv["FS25_precisionFarming"]
    local extCombineHudClass = ExtendedCombineHUDExtension or (type(pfEnv) == "table" and pfEnv.ExtendedCombineHUDExtension)
    if not RHMDraggableHUD.pfHooked and extCombineHudClass and extCombineHudClass.draw then
        RHMDraggableHUD.pfHooked = true
        extCombineHudClass.draw = Utils.overwrittenFunction(extCombineHudClass.draw, function(self, superFunc, inputHelpDisplay, posX, posY)
            local ret = superFunc(self, inputHelpDisplay, posX, posY)
            local bY = (self.backgroundBottom and self.backgroundBottom.y) or ret or (posY - (self.getHeight and self:getHeight() or 0.05))
            local bX = (self.backgroundBottom and self.backgroundBottom.x) or posX
            local bW = self.displayWidth
            self.rhm_lastBottomY = bY
            self.rhm_lastBottomX = bX
            self.rhm_lastWidth = bW
            self.rhm_lastDrawFrame = rhm_currentDrawFrame
            local targetIhd = inputHelpDisplay or rhm_activeInputHelpDisplay
            if targetIhd and bY and bY > 0.01 and bY < 0.99 then
                if not targetIhd.rhm_frameHelpMinY or bY < targetIhd.rhm_frameHelpMinY then
                    targetIhd.rhm_frameHelpMinY = bY
                end
                if not targetIhd.rhm_baseHelpBottomY or bY < targetIhd.rhm_baseHelpBottomY then
                    targetIhd.rhm_baseHelpBottomY = bY
                end
                targetIhd.rhm_lastHelpBottomY = bY
                targetIhd.rhm_lastHelpFrame = rhm_currentDrawFrame
                if bX and bX > 0.001 and bX < 0.5 then
                    targetIhd.rhm_lastDrawX = bX
                end
                if bW and bW > 0.05 and bW < 0.8 then
                    targetIhd.rhm_lastDrawWidth = bW
                end
            end
            return ret
        end)
    end

    if rhm_hooksInitialized then return end
    if not InputHelpDisplay then return end
    rhm_hooksInitialized = true

    -- Hook InputHelpDisplay main draw to capture active instance, count pending extra texts, wrap extensions, and track baseline bottom Y
    if InputHelpDisplay and InputHelpDisplay.draw then
        InputHelpDisplay.draw = Utils.overwrittenFunction(InputHelpDisplay.draw, function(self, superFunc, offsetX, offsetY)
            if not RHMDraggableHUD.mission00Hooked then
                rhm_currentDrawFrame = rhm_currentDrawFrame + 1
            end
            rhm_activeInputHelpDisplay = self
            self.rhm_frameHelpMinY = nil

            local posX, posY = self:getPosition()
            local curX = posX + (offsetX or 0)
            local curW = (self.lineBg and (self.lineBg.width or (self.lineBg.getWidth and self.lineBg:getWidth()))) or self.width
            if curX and curX > 0.001 and curX < 0.5 then
                self.rhm_lastDrawX = curX
            end
            if curW and curW > 0.05 and curW < 0.8 then
                self.rhm_lastDrawWidth = curW
            end

            if self.helpExtensions then
                for _, ext in pairs(self.helpExtensions) do
                    rhm_wrapHudExtension(ext)
                end
            end
            if self.infoExtensions then
                for _, ext in pairs(self.infoExtensions) do
                    rhm_wrapHudExtension(ext)
                end
            end

            -- EN: Count pending extra help texts before draw() processes and empties the table.
            -- UA: Рахуємо очікувані додаткові тексти до того, як draw() їх відрендерить та очистить таблицю.
            local pendingExtra = 0
            if self.extraHelpTexts then
                for _ in pairs(self.extraHelpTexts) do
                    pendingExtra = pendingExtra + 1
                end
            end
            self.rhm_lastExtraHelpCount = pendingExtra

            local ret = superFunc(self, offsetX, offsetY)

            self.rhm_lastDrawFrame = rhm_currentDrawFrame
            self.rhm_baseHelpBottomY = self.rhm_frameHelpMinY

            return ret
        end)
    end

    -- Hook InputHelpDisplay vehicle schema
    if InputHelpDisplay and InputHelpDisplay.drawVehicleSchema then
        InputHelpDisplay.drawVehicleSchema = Utils.overwrittenFunction(InputHelpDisplay.drawVehicleSchema, function(self, superFunc, posX, posY, isOnlySchema)
            rhm_activeInputHelpDisplay = self
            if self.helpExtensions then
                for _, ext in pairs(self.helpExtensions) do
                    rhm_wrapHudExtension(ext)
                end
            end
            if self.infoExtensions then
                for _, ext in pairs(self.infoExtensions) do
                    rhm_wrapHudExtension(ext)
                end
            end
            local retPosY, retCtrlPosY = superFunc(self, posX, posY, isOnlySchema)
            if retPosY and retPosY > 0.01 and retPosY < 0.99 then
                if not self.rhm_frameHelpMinY or retPosY < self.rhm_frameHelpMinY then
                    self.rhm_frameHelpMinY = retPosY
                end
            end
            if posX and posX > 0.001 and posX < 0.5 then
                self.rhm_lastDrawX = posX
            end
            self.rhm_lastSchemaBottomY = retPosY
            self.rhm_lastSchemaFrame = rhm_currentDrawFrame
            return retPosY, retCtrlPosY
        end)
    end

    -- Hook InputHelpDisplay help elements
    if InputHelpDisplay and InputHelpDisplay.drawInputHelpElement then
        InputHelpDisplay.drawInputHelpElement = Utils.overwrittenFunction(InputHelpDisplay.drawInputHelpElement, function(self, superFunc, posX, posY, helpElement, ignoreComboButtons)
            local retY = superFunc(self, posX, posY, helpElement, ignoreComboButtons)
            local currentBottom = retY or (posY - (self.lineBg and self.lineBg.height or 0.024))
            if currentBottom and currentBottom > 0.01 and currentBottom < 0.99 then
                if not self.rhm_frameHelpMinY or currentBottom < self.rhm_frameHelpMinY then
                    self.rhm_frameHelpMinY = currentBottom
                end
            end
            self.rhm_lastHelpBottomY = currentBottom
            self.rhm_lastHelpFrame = rhm_currentDrawFrame
            return retY
        end)
    end

    -- Hook InputHelpDisplay extra text (control groups, warnings, mod extras)
    if InputHelpDisplay and InputHelpDisplay.drawExtraText then
        InputHelpDisplay.drawExtraText = Utils.overwrittenFunction(InputHelpDisplay.drawExtraText, function(self, superFunc, posX, posY, text)
            local retY = superFunc(self, posX, posY, text)
            local currentBottom = retY or (posY - (self.lineBg and self.lineBg.height or 0.024))
            if currentBottom and currentBottom > 0.01 and currentBottom < 0.99 then
                if not self.rhm_frameHelpMinY or currentBottom < self.rhm_frameHelpMinY then
                    self.rhm_frameHelpMinY = currentBottom
                end
            end
            self.rhm_lastHelpBottomY = currentBottom
            self.rhm_lastHelpFrame = rhm_currentDrawFrame
            return retY
        end)
    end

    -- Draw HUD inside the base game HUD pass before controlled vehicle UI info / external HUD overlays
    if not RHMDraggableHUD.controlledHudHooked and HUD and HUD.drawControlledEntityHUD then
        RHMDraggableHUD.controlledHudHooked = true
        HUD.drawControlledEntityHUD = Utils.prependedFunction(HUD.drawControlledEntityHUD, function(hudSelf)
            if g_realisticHarvestManager and g_realisticHarvestManager.drawHUDLayer then
                g_realisticHarvestManager:drawHUDLayer()
            end
        end)
    end
end

-- Attempt immediate hook (skip on headless dedicated server)
if g_dedicatedServer == nil then
    RHMDraggableHUD.initHudHooks()
end

local function getPfHudExtension(vehicle)
    if not vehicle then return nil end
    local combine = (RHM_Api and RHM_Api.findCombine and RHM_Api.findCombine(vehicle)) or vehicle
    if combine.spec_extendedCombine and combine.spec_extendedCombine.hudExtension then
        return combine.spec_extendedCombine.hudExtension
    end
    for k, v in pairs(combine) do
        if type(k) == "string" and k:find("extendedCombine") and type(v) == "table" and v.hudExtension then
            return v.hudExtension
        end
    end
    return nil
end

local function rhm_getExtraHelpLinesCount(vehicle, ch)
    local count = 0

    -- 1. Check live queued extraHelpTexts counted at start of InputHelpDisplay.draw
    if ch and ch.rhm_lastExtraHelpCount and ch.rhm_lastExtraHelpCount > 0 then
        count = math.max(count, ch.rhm_lastExtraHelpCount)
    end

    -- 2. Check live extra texts captured this frame via g_currentMission:addExtraPrintText hook
    if rhm_extraPrintCountThisFrame and rhm_extraPrintCountThisFrame > 0 then
        count = math.max(count, rhm_extraPrintCountThisFrame)
    elseif rhm_lastExtraPrintCount and rhm_lastExtraPrintCount > 0 then
        count = math.max(count, rhm_lastExtraPrintCount)
    end

    -- 3. Check live extraPrintTexts table on mission if engine exposes it
    if g_currentMission and g_currentMission.extraPrintTexts and #g_currentMission.extraPrintTexts > 0 then
        count = math.max(count, #g_currentMission.extraPrintTexts)
    end

    -- 4. Check active vehicle and attached implements for active control groups
    local v = vehicle or (g_currentMission and g_currentMission.controlledVehicle)
    if v ~= nil then
        local checkedVehicles = {}
        local function checkVeh(veh)
            if not veh or checkedVehicles[veh] then return end
            checkedVehicles[veh] = true

            if veh.spec_cylindered then
                local sc = veh.spec_cylindered
                local numNames = (sc.controlGroupNames and #sc.controlGroupNames) or 0
                local numGroups = (sc.controlGroups and #sc.controlGroups) or 0
                local hasMultiple = (numNames > 1) or (numGroups > 1)
                local isGroupActive = (sc.currentControlGroupIndex ~= nil and sc.currentControlGroupIndex ~= 0)
                if hasMultiple and isGroupActive then
                    count = math.max(count, 1)
                end
            end

            if veh.getAttachedImplements then
                local implements = veh:getAttachedImplements()
                if implements then
                    for _, impl in ipairs(implements) do
                        if impl.object then
                            checkVeh(impl.object)
                        end
                    end
                end
            end
        end

        checkVeh(v)
        if v.rootVehicle and v.rootVehicle ~= v then
            checkVeh(v.rootVehicle)
        end

        -- 5. Check if vehicle or root has AI Mode Selection (+2 lines for ACTIVATE AI WORKER and MODE)
        local root = (v and v.rootVehicle) or v
        if root and (root.spec_aiModeSelection ~= nil or root.spec_aiJobVehicle ~= nil or (root.getIsAIActive and root:getIsAIActive())) then
            count = count + 2
        end
    end

    return count
end

local function rhm_getInputHelpDisplay()
    if rhm_activeInputHelpDisplay ~= nil then
        return rhm_activeInputHelpDisplay
    end
    if g_currentMission and g_currentMission.hud then
        local hud = g_currentMission.hud
        return hud.inputHelpDisplay or hud.inputHelp or hud.controlsHelp or hud.helpDisplay
    end
    return nil
end

---EN: Computes the docked position directly beneath the auxiliary combine telemetry bar or F1 ControlsHelp menu.
---UA: Обчислює позицію стикування під смугою додаткової телеметрії комбайна або меню довідки F1 (ControlsHelp).
function RHMDraggableHUD:getDockedPosition()
    RHMDraggableHUD.initHudHooks()

    local uiScale = self.uiScale or 1.0
    local ch = rhm_getInputHelpDisplay()
    local spacing = (ch and ch.lineOffsetY) or (0.0030 * uiScale)

    local defaultX = (g_hudAnchorLeft ~= nil and g_hudAnchorLeft > 0.001 and g_hudAnchorLeft) or (0.035 * uiScale)
    local defaultW = 0.176 * uiScale

    -- EN: Dynamic X: prioritize real-time hook, then InputHelpDisplay:getPosition(), then g_hudAnchorLeft
    -- UA: Динамічний X: пріоритет реальному хуку, потім InputHelpDisplay:getPosition(), потім g_hudAnchorLeft
    local chX = nil
    if ch and ch.rhm_lastDrawX and ch.rhm_lastDrawX > 0.001 and ch.rhm_lastDrawX < 0.5 then
        chX = ch.rhm_lastDrawX
    elseif ch and ch.getPosition then
        local px = ch:getPosition()
        if px and px > 0.001 and px < 0.5 then
            chX = px
        end
    end
    if not chX and g_hudAnchorLeft and g_hudAnchorLeft > 0.001 and g_hudAnchorLeft < 0.5 then
        chX = g_hudAnchorLeft
    end
    if not chX then
        chX = defaultX
    end

    -- EN: Dynamic Width: prioritize real-time hook width, then lineBg.width
    -- UA: Динамічна ширина: пріоритет ширині з хука, потім lineBg.width
    local chW = nil
    if ch and ch.rhm_lastDrawWidth and ch.rhm_lastDrawWidth > 0.05 and ch.rhm_lastDrawWidth < 0.8 then
        chW = ch.rhm_lastDrawWidth
    elseif ch and ch.lineBg and ch.lineBg.width and ch.lineBg.width > 0.05 then
        chW = ch.lineBg.width
    elseif ch and ch.lineBg and ch.lineBg.getWidth then
        local w = ch.lineBg:getWidth()
        if w and w > 0.05 then
            chW = w
        end
    end
    if not chW then
        chW = defaultW
    end

    local currentVeh = self.vehicle or (g_currentMission and g_currentMission.controlledVehicle)
    if currentVeh and RHM_Api and RHM_Api.findCombine then
        currentVeh = RHM_Api.findCombine(currentVeh) or currentVeh
    end

    local isF1Open = false
    if g_gameSettings and g_gameSettings.getValue then
        isF1Open = (g_gameSettings:getValue("showHelpMenu") == true)
    end
    if ch and ch.getIsVisible then
        isF1Open = isF1Open and ch:getIsVisible()
    elseif ch and ch.getVisible then
        isF1Open = isF1Open and ch:getVisible()
    end

    local baseY = nil
    local prevDrawFrame = rhm_currentDrawFrame - 1
    local isChDrawFresh = ch ~= nil and ch.rhm_lastDrawFrame ~= nil and (ch.rhm_lastDrawFrame == rhm_currentDrawFrame or ch.rhm_lastDrawFrame == prevDrawFrame)
    local isChHelpFresh = ch ~= nil and ch.rhm_lastHelpFrame ~= nil and (ch.rhm_lastHelpFrame == rhm_currentDrawFrame or ch.rhm_lastHelpFrame == prevDrawFrame)
    local isChSchemaFresh = ch ~= nil and ch.rhm_lastSchemaFrame ~= nil and (ch.rhm_lastSchemaFrame == rhm_currentDrawFrame or ch.rhm_lastSchemaFrame == prevDrawFrame)

    -- Priority 1: Ground-truth lowest Y recorded from InputHelpDisplay.draw this frame (or immediately preceding pass)
    if isChDrawFresh and ch.rhm_baseHelpBottomY then
        baseY = ch.rhm_baseHelpBottomY
    end

    -- Priority 2: Any help element or wrapped extension drawn in the current frame
    if isChHelpFresh and ch.rhm_lastHelpBottomY then
        if not baseY or ch.rhm_lastHelpBottomY < baseY then
            baseY = ch.rhm_lastHelpBottomY
        end
    end

    -- Priority 3: Real-time telemetry extension drawn this frame (or initial-frame overlay position before hook fires)
    local pfExt = getPfHudExtension(currentVeh)
    if pfExt then
        rhm_wrapHudExtension(pfExt)
        if pfExt.rhm_lastDrawFrame ~= nil and (pfExt.rhm_lastDrawFrame == rhm_currentDrawFrame or pfExt.rhm_lastDrawFrame == prevDrawFrame) and pfExt.rhm_lastBottomY then
            if not baseY or pfExt.rhm_lastBottomY < baseY then
                baseY = pfExt.rhm_lastBottomY
            end
        elseif pfExt.rhm_lastDrawFrame == nil and pfExt.backgroundBottom and pfExt.backgroundBottom.y
            and pfExt.backgroundBottom.y > 0.05 and pfExt.backgroundBottom.y < 0.95 then
            if not baseY or pfExt.backgroundBottom.y < baseY then
                baseY = pfExt.backgroundBottom.y
            end
        end
    end

    -- Priority 4: Vehicle schema drawn in the current frame
    if isChSchemaFresh and ch.rhm_lastSchemaBottomY then
        if not baseY or ch.rhm_lastSchemaBottomY < baseY then
            baseY = ch.rhm_lastSchemaBottomY
        end
    end

    -- Priority 5: Fallback if hooks have not fired in the current frame
    if not baseY then
        if isF1Open and ch and ch.rhm_lastHelpBottomY and ch.rhm_lastHelpBottomY > 0.02 and ch.rhm_lastHelpBottomY < 0.98 then
            baseY = ch.rhm_lastHelpBottomY
        elseif not isF1Open and ch and ch.rhm_lastSchemaBottomY and ch.rhm_lastSchemaBottomY > 0.02 and ch.rhm_lastSchemaBottomY < 0.98 then
            baseY = ch.rhm_lastSchemaBottomY
        elseif isF1Open and ch then
            local numItems = 0
            if ch.helpList and ch.helpList.items then
                numItems = #ch.helpList.items
            elseif ch.helpList and ch.helpList.entries then
                numItems = #ch.helpList.entries
            elseif ch.entries then
                numItems = #ch.entries
            else
                numItems = 13
            end
            local itemH = 0.0260 * uiScale
            local listTopY = 0.816 * uiScale
            baseY = math.max(0.12, listTopY - (numItems * itemH))
        else
            local chY = ch and ((ch.getY and ch:getY()) or ch.y)
            baseY = (chY and chY > 0.70 and chY < 0.98 and chY) or 0.878
        end
    end

    -- EN: Account for extra print texts below the F1 menu only when hook data is not yet available
    -- UA: Враховуємо додаткові тексти під меню F1 тільки коли дані хука ще недоступні
    if isF1Open and (not isChDrawFresh or not ch.rhm_baseHelpBottomY) then
        local extraLines = rhm_getExtraHelpLinesCount(currentVeh, ch)
        if extraLines > 0 then
            local itemH = (ch and ch.lineBg and ch.lineBg.height) or (ch and ch.entryHeight) or (ch and ch.lineHeight) or (0.0260 * uiScale)
            local rowSpacing = (ch and ch.lineOffsetY) or spacing or (0.0030 * uiScale)
            baseY = baseY - (extraLines * (itemH + rowSpacing))
        end
    end

    local dockY = baseY - spacing - self.height

    -- Overflow Guard: if F1 + extensions is extremely tall and would push HUD off screen bottom,
    -- position HUD to the right side of F1 instead of clipping off screen
    local minSafeY = 0.015 * uiScale
    if dockY < minSafeY then
        if baseY < (minSafeY + self.height + spacing) then
            local sideX = chX + chW + (0.008 * uiScale)
            local sideY = math.min(0.85 * uiScale, ((ch and ch.getY and ch:getY()) or (ch and ch.y) or 0.85) - self.height)
            sideY = math.max(minSafeY, math.min(1.0 - self.height - minSafeY, sideY))
            return sideX, sideY, chW
        else
            dockY = minSafeY
        end
    end

    return chX, dockY, chW
end
