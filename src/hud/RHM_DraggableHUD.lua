-- EN: Minimalist on-screen telemetry HUD for Realistic Harvesting.
--     Uses the authentic rounded capsule slices (rhm_atlas.dds) with 3-part border rendering.
--     Tinted with the game HUD background color (HUD.COLOR.BACKGROUND), like the F1 help.
--     Docks dynamically beneath the auxiliary combine telemetry bar or F1 ControlsHelp menu.
--     Dynamically tracks the F1 help menu toggle via g_gameSettings showHelpMenu.
--     Supports interactive click-to-cycle metrics (t/h <-> ha/h, Loss <-> Speed, Moisture <-> Yield).
-- UA: Мінімалістичний телеметричний HUD для Realistic Harvesting.
--     Використовує текстуру капсули (rhm_atlas.dds) з 3-компонентними заокругленими кутами.
--     Тонований кольором фону HUD гри (HUD.COLOR.BACKGROUND), як довідка F1.
--     Приліпає динамічно під смугу додаткової телеметрії комбайна або меню довідки F1 (ControlsHelp).
--     Динамічно відстежує відкриття/закриття F1 через g_gameSettings showHelpMenu.
--     Підтримує інтерактивне перемикання показників кліком (т/ч <-> га/ч, Втрати <-> Швидкість, Волога <-> Урожайність).

local HUD_BG_COLOR = HUD.COLOR.BACKGROUND
local DOCK_INNER_BG = {0.04, 0.08, 0.02, 0.60}
local SNAP_OUTER_COLOR = {0.0, 0.0, 0.0, 0.88}
local SNAP_GREEN_FALLBACK = {0.61, 0.85, 0.15, 1.0}
local HUD_HEADER_HEIGHT_BASE = 0.0205
local HUD_BODY_HEIGHT_COMPACT = 0.042
local HUD_BODY_HEIGHT_EXPANDED = 0.082
local HUD_BRAND_TITLE = "REALISTIC HARVESTING"
local cachedHudVersionText = nil

local function getHudVersionText()
    if cachedHudVersionText == nil and RHM_Api ~= nil and RHM_Api.VERSION ~= nil then
        cachedHudVersionText = "v" .. tostring(RHM_Api.VERSION)
    end
    return cachedHudVersionText or "v1.6.6.0-beta-1"
end

local function renderPanelSlice(overlay, sx, sy, sw, sh, uvs)
    if sw <= 0 or sh <= 0 or not uvs then return end
    overlay:setPosition(sx, sy)
    overlay:setDimension(sw, sh)
    overlay:setUVs(uvs)
    overlay:render()
end

RHMDraggableHUD = {}
RHMDraggableHUD.__index = RHMDraggableHUD

function RHMDraggableHUD.new(modDirectory, settings)
    local self = setmetatable({}, RHMDraggableHUD)

    self.modDirectory = modDirectory
    self.settings = settings
    self.vehicle = nil

    self.data = {
        load = 0,
        yield = 0,
        speed = 0,
        cropLoss = 0,
        tonPerHour = 0,
        litersPerHour = 0,
        recommendedSpeed = 0,
        moisture = 0,
        hectaresPerHour = 0
    }

    self.displayData = {
        load = 0,
        yield = 0,
        speed = 0,
        cropLoss = 0,
        tonPerHour = 0,
        litersPerHour = 0,
        recommendedSpeed = 0,
        moisture = 0,
        hectaresPerHour = 0
    }

    self.displayTimer = 0
    self.cachedCells = nil

    self.displayModes = {
        cell1 = "load",
        cell2 = "loss",
        cell3 = "moisture",
        cell4 = "yield",
        cell4_weed = "weed",
        cell5 = "flowRate",
        cell6 = "yield",
        cell7 = "area",
        cell8 = "mass"
    }

    if settings and type(settings.hudCellModes) == "table" then
        for k, v in pairs(settings.hudCellModes) do
            if self.displayModes[k] ~= nil and type(v) == "string" and v ~= "" then
                self.displayModes[k] = v
            end
        end
    end

    self.uiScale = 1.0
    self.width = 0.176
    self.height = self:getExpectedHeight()

    self.rectOverlay = nil
    self.bgTopOverlay = nil
    self.bgMidOverlay = nil
    self.bgBotOverlay = nil
    self.icons = {}

    self.isDragging = false
    self.hasMoved = false
    self.isNearDock = false

    return self
end

function RHMDraggableHUD:load()
    self.uiScale = 1.0
    if g_gameSettings then
        self.uiScale = g_gameSettings:getValue("uiScale") or 1.0
    end

    self.height = self:getExpectedHeight()
    self.width  = 0.176 * self.uiScale

    -- 1. Load authentic FS25 rounded panel texture from unified atlas
    if not self.roundedOverlay then
        local panelTexturePath = self.modDirectory .. "textures/rhm_atlas.dds"
        self.roundedOverlay = Overlay.new(panelTexturePath, 0, 0, 1, 1)

        -- 9-slice UVs from rhm_atlas.dds (panel_rounded slot at X: 0, Y: 384, Size: 64x64)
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

    -- 2. Solid 1x1 overlay for dividers and underline indicators (solid_white at X: 512, Y: 256)
    self.iconAtlasPath = self.modDirectory .. "textures/rhm_atlas.dds"
    self.bgUVs = GuiUtils.getUVs({516, 260, 56, 56}, {1024, 1024})
    self.rectOverlay = Overlay.new(self.iconAtlasPath, 0, 0, 1, 1)
    if self.bgUVs then
        self.rectOverlay:setUVs(self.bgUVs)
    end

    local dockX, dockY, dockW = self:getDockedPosition()
    if self.settings and self.settings.hudPosX ~= nil and self.settings.hudPosY ~= nil then
        self.x = self.settings.hudPosX
        self.y = self.settings.hudPosY
        self.width = dockW
        self.isSnapped = false
    else
        self.x = dockX
        self.y = dockY
        self.width = dockW
        self.isSnapped = true
    end

    self:loadIcons(self.uiScale)

    rhm_log("RHM [UI]: RHMDraggableHUD (PF style) loaded successfully")
end

function RHMDraggableHUD:getHeaderHeight()
    return HUD_HEADER_HEIGHT_BASE * (self.uiScale or 1.0)
end

function RHMDraggableHUD:getExpectedHeight()
    local hudStyle = (self.settings and self.settings.hudStyle) or 2
    local bodyH = (hudStyle == 2 and HUD_BODY_HEIGHT_EXPANDED or HUD_BODY_HEIGHT_COMPACT)
    return (bodyH + HUD_HEADER_HEIGHT_BASE) * (self.uiScale or 1.0)
end

function RHMDraggableHUD:updateLayout()
    self.height = self:getExpectedHeight()
    self.cachedCells = nil
    if self.isSnapped then
        local dockX, dockY, dockW = self:getDockedPosition()
        self.x = dockX
        self.y = dockY
        self.width = dockW
    end
end

function RHMDraggableHUD:loadIcons(uiScale)
    self.height = self:getExpectedHeight()
    self.width  = 0.176 * self.uiScale

    local iconHeight = 0.024 * self.uiScale
    local iconWidth  = iconHeight / g_screenAspectRatio

    local atlasPath = self.iconAtlasPath or (self.modDirectory .. "textures/rhm_atlas.dds")
    local atlasSize = {1024, 1024}
    local iconPx = 64

    local iconDefs = {
        load         = {0,     256, iconPx, iconPx},
        yield        = {64,    256, iconPx, iconPx},
        productivity = {128,   256, iconPx, iconPx},
        moisture     = {192,   256, iconPx, iconPx},
        loss         = {256,   256, iconPx, iconPx},
        speed        = {320,   256, iconPx, iconPx},
        weed         = {384,   256, iconPx, iconPx},
        area_rate    = {448,   256, iconPx, iconPx},
        field        = {64,    320, iconPx, iconPx},
        trip         = {0,     320, iconPx, iconPx},
        history      = {256,   320, iconPx, iconPx}
    }

    for name, uvRect in pairs(iconDefs) do
        local icon = Overlay.new(atlasPath, 0, 0, iconWidth, iconHeight)
        icon:setUVs(GuiUtils.getUVs(uvRect, atlasSize))
        icon:setColor(1, 1, 1, 0.95)
        self.icons[name] = icon
    end

    if self.settings.showLoad == nil then self.settings.showLoad = true end
    if self.settings.showYield == nil then self.settings.showYield = true end
    if self.settings.showSpeed == nil then self.settings.showSpeed = true end
    if self.settings.showCropLoss == nil then self.settings.showCropLoss = true end
    if self.settings.showProductivity == nil then self.settings.showProductivity = true end
    if self.settings.showMoisture == nil then self.settings.showMoisture = true end
    if self.settings.showWeeds == nil then self.settings.showWeeds = true end
    self.settings.hudDocked = true
end

-- Frame tracking for dynamic HUD docking
local rhm_currentDrawFrame = 0
local rhm_hooksInitialized = false
local rhm_activeInputHelpDisplay = nil
local rhm_extraPrintCountThisFrame = 0
local rhm_lastExtraPrintCount = 0

-- EN: Dynamically wraps an InputHelpDisplay extension instance (e.g. AIModeSelection, combine telemetry)
--     so its rendered bottom Y is captured every frame even when F1 is collapsed.
-- UA: Динамічно обгортає екземпляр розширення InputHelpDisplay, щоб нижня межа Y фіксувалася щокадру навіть при згорнутому F1.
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

local function rhm_initHudHooks()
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
        if Mission00 and Mission00.draw then
            RHMDraggableHUD.mission00Hooked = true
            Mission00.draw = Utils.prependedFunction(Mission00.draw, rhm_onPreDraw)
        elseif FSBaseMission and FSBaseMission.draw then
            RHMDraggableHUD.mission00Hooked = true
            FSBaseMission.draw = Utils.prependedFunction(FSBaseMission.draw, rhm_onPreDraw)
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

-- Attempt immediate hook
rhm_initHudHooks()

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
    rhm_initHudHooks()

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

function RHMDraggableHUD:getPosition()
    if self.settings and self.settings.hudPosX ~= nil and self.settings.hudPosY ~= nil then
        return self.settings.hudPosX, self.settings.hudPosY
    end
    return self:getDockedPosition()
end

function RHMDraggableHUD:setPosition(x, y)
    self.x = x
    self.y = y
    if self.settings then
        self.settings.hudPosX = x
        self.settings.hudPosY = y
    end
end

function RHMDraggableHUD:setVehicle(vehicle)
    local vehicleChanged = (self.vehicle ~= vehicle)
    if vehicleChanged then
        self.cachedCells = nil
        self.displayTimer = 0
    end
    self.vehicle = vehicle
    if vehicle then
        local spec = vehicle.spec_rhm_Combine
        local vData = spec and spec.data
        if vehicleChanged then
            -- Immediately snap raw and smoothed data to prevent previous vehicle's values leaking
            self.data = self.data or {}
            self.displayData = self.displayData or {}
            self.data.load             = (vData and vData.load) or 0
            self.data.yield            = (vData and vData.yield) or 0
            self.data.cropLoss         = (vData and vData.cropLoss) or 0
            self.data.tonPerHour       = (vData and vData.tonPerHour) or 0
            self.data.litersPerHour    = (vData and vData.litersPerHour) or 0
            self.data.recommendedSpeed = (vData and vData.recommendedSpeed) or 0
            self.data.targetSpeed      = (vData and (vData.targetSpeed or vData.recommendedSpeed)) or 0
            self.data.moisture         = (vData and vData.moisture) or 0
            self.data.hectaresPerHour  = (vData and vData.hectaresPerHour) or 0
            local carrier = (rhm_Combine and rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(vehicle)) or vehicle
            local vSpeed = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or 0
            if vSpeed < 0.2 and carrier and carrier.getLastSpeed then
                vSpeed = carrier:getLastSpeed()
            end
            self.data.speed            = vSpeed
            self.data.weedRatio        = (vData and vData.weedRatio) or 0
            self.data.effectiveHp      = (vData and vData.effectiveHp) or 0
            self.data.clogLevel        = (vData and vData.clogLevel) or 0
            self.data.clogState        = (vData and vData.clogState) or 0
            self.data.clogCause        = (vData and vData.clogCause) or 0
            self.data.isClogReversing  = (vData and vData.isClogReversing == true) and 1 or 0

            for k, v in pairs(self.data) do
                self.displayData[k] = v
            end
        else
            self:update(0)
        end
    else
        for k, _ in pairs(self.data) do
            self.data[k] = 0
        end
        if self.displayData then
            for k, _ in pairs(self.displayData) do
                self.displayData[k] = 0
            end
        end
        self.cachedCells = nil
    end
end

local function smoothField(curr, target, dtSec, isStationary, tauHarvest, tauStop)
    curr = curr or 0
    target = target or 0
    if isStationary and target <= 0.01 then
        local tau = tauStop or 0.15
        local b = 1.0 - math.exp(-dtSec / tau)
        local res = curr + (0 - curr) * b
        return (res < 0.02) and 0 or res
    end
    local tau = tauHarvest or 0.60
    local b = 1.0 - math.exp(-dtSec / tau)
    return curr + (target - curr) * b
end

function RHMDraggableHUD:update(dt)
    local vehicle = self.vehicle
    if not vehicle then return end

    local spec = vehicle.spec_rhm_Combine
    if not spec or not spec.data then return end

    -- Raw synced data from combine
    self.data.load             = spec.data.load or 0
    self.data.yield            = spec.data.yield or 0
    self.data.cropLoss         = spec.data.cropLoss or 0
    self.data.tonPerHour       = spec.data.tonPerHour or 0
    self.data.litersPerHour    = spec.data.litersPerHour or 0
    self.data.recommendedSpeed = spec.data.recommendedSpeed or 0
    self.data.targetSpeed      = spec.data.targetSpeed or spec.data.recommendedSpeed or 0
    self.data.moisture         = spec.data.moisture or 0
    self.data.hectaresPerHour  = spec.data.hectaresPerHour or 0
    local carrier = (rhm_Combine and rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(vehicle)) or vehicle
    local vSpeed = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or 0
    if vSpeed < 0.2 and carrier and carrier.getLastSpeed then
        vSpeed = carrier:getLastSpeed()
    end
    self.data.speed            = vSpeed
    self.data.weedRatio        = spec.data.weedRatio or 0
    self.data.effectiveHp      = spec.data.effectiveHp or 0
    self.data.clogLevel        = spec.data.clogLevel or 0
    self.data.clogState        = spec.data.clogState or 0
    self.data.clogCause        = spec.data.clogCause or 0
    self.data.isClogReversing  = (spec.data.isClogReversing == true) and 1 or 0

    if not self.displayData then
        self.displayData = {}
        for k, v in pairs(self.data) do
            self.displayData[k] = v
        end
    end

    -- Visual display smoothing (simulates CEBIS / CommandCenter LCD filter)
    local dtSec = math.min(0.2, math.max(0.001, (dt or 16) / 1000.0))
    local isStationary = (self.data.speed < 0.4)
    if isStationary then
        self.data.tonPerHour = 0
        self.data.litersPerHour = 0
        self.data.hectaresPerHour = 0
    end

    self.displayData.load            = smoothField(self.displayData.load, self.data.load, dtSec, isStationary, 0.45, 0.20)
    self.displayData.cropLoss        = smoothField(self.displayData.cropLoss, self.data.cropLoss, dtSec, isStationary, 0.60, 0.15)
    self.displayData.tonPerHour      = smoothField(self.displayData.tonPerHour, self.data.tonPerHour, dtSec, isStationary, 0.70, 0.15)
    self.displayData.litersPerHour   = smoothField(self.displayData.litersPerHour, self.data.litersPerHour, dtSec, isStationary, 0.70, 0.15)
    self.displayData.hectaresPerHour = smoothField(self.displayData.hectaresPerHour, self.data.hectaresPerHour, dtSec, isStationary, 0.70, 0.15)
    self.displayData.yield           = smoothField(self.displayData.yield, self.data.yield, dtSec, isStationary, 0.70, 0.25)
    self.displayData.weedRatio       = smoothField(self.displayData.weedRatio, self.data.weedRatio, dtSec, isStationary, 0.60, 0.20)
    self.displayData.effectiveHp     = self.data.effectiveHp or 0
    self.displayData.clogLevel       = self.data.clogLevel
    self.displayData.clogState       = self.data.clogState
    self.displayData.clogCause       = self.data.clogCause
    self.displayData.isClogReversing = self.data.isClogReversing

    -- EN: Moisture should not decay to 0 simply because combine stopped at headland or paused.
    -- UA: Вологість не повинна зникати до 0 тільки через те, що комбайн зупинився або очікує.
    if self.settings and self.settings.enableMoisture == false then
        self.displayData.moisture = 0
    elseif (self.data.moisture or 0) > 0.1 then
        local tauM = 0.80
        local bM = 1.0 - math.exp(-dtSec / tauM)
        self.displayData.moisture = (self.displayData.moisture or self.data.moisture) + (self.data.moisture - (self.displayData.moisture or self.data.moisture)) * bM
    else
        self.displayData.moisture = 0
    end
    self.displayData.speed           = self.data.speed
    self.displayData.recommendedSpeed= self.data.recommendedSpeed
    self.displayData.targetSpeed     = self.data.targetSpeed

    -- Digital refresh cadence: refresh cell strings at 4 Hz (every 250ms)
    self.displayTimer = (self.displayTimer or 0) + (dt or 16)
    if self.displayTimer >= 250 or not self.cachedCells then
        self.displayTimer = 0
        self.cachedCells = self:buildActiveCells()
    end
end

function RHMDraggableHUD:drawPanelBackground(x, y, w, h, color)
    if not self.roundedOverlay or not self.roundedUVs then return end

    local c = color or HUD_BG_COLOR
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

    local uvs = self.roundedUVs
    renderPanelSlice(overlay, leftX, bottomY, cornerW, cornerH, uvs.bottomLeft)
    renderPanelSlice(overlay, centerX, bottomY, centerW, cornerH, uvs.bottom)
    renderPanelSlice(overlay, rightX, bottomY, cornerW, cornerH, uvs.bottomRight)

    renderPanelSlice(overlay, leftX, centerY, cornerW, centerH, uvs.left)
    renderPanelSlice(overlay, centerX, centerY, centerW, centerH, uvs.center)
    renderPanelSlice(overlay, rightX, centerY, cornerW, centerH, uvs.right)

    renderPanelSlice(overlay, leftX, topY, cornerW, cornerH, uvs.topLeft)
    renderPanelSlice(overlay, centerX, topY, centerW, cornerH, uvs.top)
    renderPanelSlice(overlay, rightX, topY, cornerW, cornerH, uvs.topRight)
end

function RHMDraggableHUD:drawRect(x, y, w, h, r, g, b, a)
    if not self.rectOverlay then return end
    self.rectOverlay:setPosition(x, y)
    self.rectOverlay:setDimension(w, h)
    self.rectOverlay:setColor(r, g, b, a or 1.0)
    self.rectOverlay:render()
end

function RHMDraggableHUD:drawBorder(x, y, w, h, r, g, b, a, thickness)
    local t = thickness or (0.0010 * (self.uiScale or 1.0))
    self:drawRect(x, y, w, t, r, g, b, a)
    self:drawRect(x, y + h - t, w, t, r, g, b, a)
    self:drawRect(x, y + t, t, h - 2 * t, r, g, b, a)
    self:drawRect(x + w - t, y + t, t, h - 2 * t, r, g, b, a)
end

function RHMDraggableHUD:drawDockSnapPlaceholder(dockX, dockY, dockW, dockH)
    if not self.roundedOverlay or not self.roundedUVs then return end

    local uiScale = self.uiScale or 1.0
    local padX = 0.0035 * uiScale
    local padY = 0.0025 * uiScale
    local slotX = dockX - padX
    local slotY = dockY - padY
    local slotW = dockW + (padX * 2)
    local slotH = (dockH or self.height) + (padY * 2)

    local greenBase = (RHM_UIColors and RHM_UIColors.GREEN) or SNAP_GREEN_FALLBACK
    local pulse = 0.85 + 0.15 * math.sin((g_time or 0) * 0.008)
    local r = greenBase[1] * pulse
    local g = greenBase[2] * pulse
    local b = greenBase[3] * pulse

    -- 1. Outer rounded rectangle in magnetic green
    SNAP_OUTER_COLOR[1] = r
    SNAP_OUTER_COLOR[2] = g
    SNAP_OUTER_COLOR[3] = b
    self:drawPanelBackground(slotX, slotY, slotW, slotH, SNAP_OUTER_COLOR)

    -- 2. Inner rounded cutout (creates a crisp rounded outline with soft glowing fill)
    local thickness = 0.0012 * uiScale
    local inX = slotX + thickness
    local inY = slotY + thickness
    local inW = slotW - (thickness * 2)
    local inH = slotH - (thickness * 2)
    self:drawPanelBackground(inX, inY, inW, inH, DOCK_INNER_BG)
end

function RHMDraggableHUD:isVisible()
    if not (g_currentMission and g_currentMission:getIsClient()) then
        return false
    end
    if not (self.settings and self.settings.showHUD) then
        return false
    end
    if not self.vehicle then
        return false
    end
    if g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible() then
        return false
    end
    if g_currentMission.hud and g_currentMission.hud.getIsVisible and not g_currentMission.hud:getIsVisible() then
        return false
    end
    return true
end

local function resetHudTextRenderState()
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

function RHMDraggableHUD:draw()
    if not self:isVisible() then return end

    if not self.roundedOverlay then
        self:load()
    end
    if not self.roundedOverlay then return end

    resetHudTextRenderState()

    self.lastDrawFrame = rhm_currentDrawFrame

    -- Update docked coordinates dynamically each frame to track F1 toggle & PF movement
    local hudStyle = (self.settings and self.settings.hudStyle) or 2
    local expectedHeight = self:getExpectedHeight()
    if math.abs(self.height - expectedHeight) > 0.001 then
        self:updateLayout()
    end

    local dockX, dockY, dockW = self:getDockedPosition()
    self.width = dockW

    if not self.isDragging then
        if self.settings and self.settings.hudPosX ~= nil and self.settings.hudPosY ~= nil then
            local screenMargin = 0.003
            self.x = math.max(screenMargin, math.min(1.0 - self.width - screenMargin, self.settings.hudPosX))
            self.y = math.max(screenMargin, math.min(1.0 - self.height - screenMargin, self.settings.hudPosY))
            self.isSnapped = false
        else
            self.x = dockX
            self.y = dockY
            self.isSnapped = true
        end
    end

    -- 1. If currently dragging AND in auto-snap zone: illuminate the target dock slot with rounded outline
    if self.isDragging and self.hasMoved and self.isNearDock then
        self:drawDockSnapPlaceholder(dockX, dockY, dockW, self.height)
    end

    local x = self.x
    local y = self.y
    local w = self.width
    local h = self.height

    -- 2. Authentic FS25 Translucent Rounded Background for HUD
    self:drawPanelBackground(x, y, w, h, HUD_BG_COLOR)

    -- 2b. Seamless bold top branding strip (no dark rect overlay — shares native rounded glass)
    local hdrH = self:getHeaderHeight()
    local bodyH = h - hdrH
    local hdrY = y + bodyH
    local hdrLineY = math.floor(hdrY / g_pixelSizeY + 0.5) * g_pixelSizeY
    self:drawRect(x + 0.006 * self.uiScale, hdrLineY, w - 0.012 * self.uiScale, g_pixelSizeY, 1.0, 1.0, 1.0, 0.25)
    self:drawRect(x + 0.0060 * self.uiScale, hdrY + hdrH * 0.22, 0.0022 * self.uiScale, hdrH * 0.56, 0.525, 0.710, 0.0, 1.0)

    local brandFontSize = 0.0114 * self.uiScale
    local verFontSize = 0.0106 * self.uiScale
    local verText = getHudVersionText()
    local brandX = x + 0.0110 * self.uiScale
    local verRightX = x + w - 0.0065 * self.uiScale
    setTextBold(true)
    if getTextWidth ~= nil then
        local availW = (verRightX - brandX) - (0.006 * self.uiScale)
        local totalW = (getTextWidth(brandFontSize, HUD_BRAND_TITLE) or 0) + (getTextWidth(verFontSize, verText) or 0)
        if totalW > availW and totalW > 0 and availW > 0 then
            local shrink = availW / totalW
            brandFontSize = brandFontSize * shrink
            verFontSize = verFontSize * shrink
        end
    end
    local brandY = hdrY + (hdrH - brandFontSize * 0.72) * 0.5
    local verY = hdrY + (hdrH - verFontSize * 0.72) * 0.5

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextColor(0.0, 0.0, 0.0, 0.70)
    renderText(brandX + g_pixelSizeX, brandY - g_pixelSizeY, brandFontSize, HUD_BRAND_TITLE)
    setTextColor(1.0, 1.0, 1.0, 1.0)
    renderText(brandX, brandY, brandFontSize, HUD_BRAND_TITLE)

    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextColor(0.0, 0.0, 0.0, 0.70)
    renderText(verRightX + g_pixelSizeX, verY - g_pixelSizeY, verFontSize, verText)
    setTextColor(0.62, 0.94, 0.12, 1.0)
    renderText(verRightX, verY, verFontSize, verText)

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(false)

    -- ── Render Stacked Cells ──────────────────────────────────────────────
    local cells = self.cachedCells or self:buildActiveCells()
    local numCells = #cells
    if numCells == 0 then
        resetHudTextRenderState()
        return
    end

    if hudStyle == 1 then
        -- Compact 1-row rendering (cells 1 to 4)
        local cellW = w / math.max(1, numCells)
        local iconH = 0.022 * self.uiScale
        local iconW = iconH / g_screenAspectRatio
        local numTextSize  = 0.0145 * self.uiScale
        local unitTextSize = 0.0078 * self.uiScale

        local currentX = x
        for i, cell in ipairs(cells) do
            local cellEndX = currentX + cellW
            if i < numCells then
                self:drawRect(cellEndX - g_pixelSizeX, y + 0.007 * self.uiScale, g_pixelSizeX, bodyH - 0.014 * self.uiScale, 1.0, 1.0, 1.0, 0.25)
            end
            self:renderCell(cell, currentX, y, cellW, bodyH, iconW, iconH, numTextSize, unitTextSize)
            currentX = cellEndX
        end
    else
        -- Expanded 2-row rendering (Row 1: cells 1..4, Row 2: cells 5..8)
        local rowH = bodyH * 0.5
        local cols = 4
        local cellW = w / cols
        local iconH = 0.020 * self.uiScale
        local iconW = iconH / g_screenAspectRatio
        local numTextSize  = 0.0135 * self.uiScale
        local unitTextSize = 0.0075 * self.uiScale

        -- Horizontal divider between Row 1 and Row 2
        -- EN: One pixel thick like the game HUD separators, so it never falls between two pixel rows
        -- UA: Товщина один піксель, як у роздільників HUD гри, тому лінія не губиться між рядками пікселів
        local midY = y + rowH
        self:drawRect(x + 0.006 * self.uiScale, midY - g_pixelSizeY * 0.5, w - 0.012 * self.uiScale, g_pixelSizeY, 1.0, 1.0, 1.0, 0.25)

        -- Row 1: Machine & Field Conditions (cells 1 to 4)
        local row1Y = midY
        local curX = x
        for c = 1, cols do
            local cell = cells[c]
            local cellEndX = curX + cellW
            if c < cols then
                self:drawRect(cellEndX - g_pixelSizeX, row1Y + 0.004 * self.uiScale, g_pixelSizeX, rowH - 0.008 * self.uiScale, 1.0, 1.0, 1.0, 0.25)
            end
            if cell then
                self:renderCell(cell, curX, row1Y, cellW, rowH, iconW, iconH, numTextSize, unitTextSize)
            end
            curX = cellEndX
        end

        -- Row 2: Yield & Production Monitor (cells 5 to 8)
        local row2Y = y
        curX = x
        for c = 1, cols do
            local cell = cells[4 + c]
            local cellEndX = curX + cellW
            if c < cols then
                self:drawRect(cellEndX - g_pixelSizeX, row2Y + 0.004 * self.uiScale, g_pixelSizeX, rowH - 0.008 * self.uiScale, 1.0, 1.0, 1.0, 0.25)
            end
            if cell then
                self:renderCell(cell, curX, row2Y, cellW, rowH, iconW, iconH, numTextSize, unitTextSize)
            end
            curX = cellEndX
        end
    end

    local spec = self.vehicle and self.vehicle.spec_rhm_Combine
    if spec and spec.resetHoldProgress and spec.resetHoldProgress > 0 then
        local barH = 0.005 * self.uiScale
        local barY = y - barH - (0.001 * self.uiScale)
        local barW = w
        self:drawRect(x, barY, barW, barH, 0.1, 0.1, 0.1, 0.85)
        self:drawRect(x, barY, barW * spec.resetHoldProgress, barH, 0.55, 0.72, 0.0, 0.95)
    end

    resetHudTextRenderState()
end

---EN: Returns short uppercase header title for a given HUD cell icon or mode.
---UA: Повертає короткий заголовок комірки для заданої іконки або режиму HUD.
function RHMDraggableHUD:getCellHeader(keyName)
    if not keyName then return "" end
    local key = "rhm_hud_hdr_" .. keyName
    if g_i18n and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    if keyName == "load" then return "LOAD"
    elseif keyName == "power" or keyName == "loadHp" then return "POWER"
    elseif keyName == "loss" then return "LOSS"
    elseif keyName == "speed" then return "SPEED"
    elseif keyName == "moisture" or keyName == "moistureStatus" then return "MOISTURE"
    elseif keyName == "weed" then return "WEED"
    elseif keyName == "weed_drag" or keyName == "weedDrag" then return "WEED DRAG"
    elseif keyName == "productivity" or keyName == "flowRate" then return "FLOW RATE"
    elseif keyName == "throughput" or keyName == "tonPerHour" then return "THROUGHPUT"
    elseif keyName == "yield" then return "YIELD"
    elseif keyName == "avg_yield" or keyName == "avgYield" then return "AVG YIELD"
    elseif keyName == "area_rate" or keyName == "workRate" or keyName == "hectaresPerHour" then return "WORK RATE"
    elseif keyName == "field" or keyName == "area" then return "AREA"
    elseif keyName == "trip" or keyName == "mass" then return "TOTAL MASS"
    elseif keyName == "volume" then return "VOLUME"
    elseif keyName == "history" or keyName == "time" then return "WORK TIME"
    end
    return string.upper(keyName)
end

---EN: Splits a composite unit string into primary unit and secondary metadata.
---UA: Розділяє складений підпис одиниці на основну одиницю та вторинні метадані.
function RHMDraggableHUD:splitUnitString(unitStr)
    if not unitStr or unitStr == "" or unitStr == "OFF" then
        return "", "", false, nil, nil
    end

    if unitStr:sub(1, 1) == "[" and unitStr:find("%]") then
        local closeIdx = unitStr:find("%]")
        local rankPart = unitStr:sub(1, closeIdx)
        local restPart = unitStr:sub(closeIdx + 1):match("^%s*(.-)$") or ""
        if rankPart == "[AVG]" then
            return restPart, "AVG", false, nil, nil
        end
        return "", unitStr, true, rankPart, restPart
    end

    local pipeIdx = unitStr:find("|")
    if pipeIdx then
        local pUnit = unitStr:sub(1, pipeIdx - 1):match("^%s*(.-)%s*$") or ""
        local sInfo = unitStr:sub(pipeIdx + 1):match("^%s*(.-)%s*$") or ""
        return pUnit, sInfo, false, nil, nil
    end

    if unitStr:sub(1, 1) == "/" then
        local tgt, pUnit = unitStr:match("^(/%s*[%d%.]+)%s*(.-)$")
        if tgt then
            return pUnit or "", tgt, false, nil, nil
        end
    end

    local pUnit, pctPart = unitStr:match("^(.-)%s*(%b())$")
    if pUnit and pctPart then
        return pUnit, pctPart, false, nil, nil
    end

    return unitStr, "", false, nil, nil
end

local function rhm_getTextWidth(size, text, defaultFallback)
    if not text or text == "" then return 0 end
    if getTextWidth then
        local w = getTextWidth(size, text)
        if w and w > 0 then return w end
    end
    return defaultFallback or (#text * size * 0.52)
end

local function calcFitScale(totalW, maxW)
    if totalW > maxW and maxW > 0 then
        return math.max(0.68, maxW / totalW)
    end
    return 1.0
end

function RHMDraggableHUD:renderCell(cell, cellX, cellY, cellW, cellH, iconW, iconH, numTextSize, unitTextSize)
    local layoutMode = (self.settings and self.settings.hudLayout == 2) and 2 or 1

    -- EN: Laid out like the game combine box: spacings in pixels, icon after the padding, each text line centred in the column after it
    -- UA: Як у комбайновій панелі гри: відступи в пікселях, кожен рядок по центру колонки після іконки
    local padX = getNormalizedScreenValues(5 * self.uiScale, 0)
    local partSpacingX = getNormalizedScreenValues(2 * self.uiScale, 0)

    -- Icon (vertically centered on the left of cell)
    local icon = self.icons[cell.iconName]
    local iconX = cellX + padX
    local iconY = cellY + (cellH - iconH) * 0.50
    if icon then
        icon:setPosition(iconX, iconY)
        icon:setDimension(iconW, iconH)
        icon:setColor(1.0, 1.0, 1.0, 0.95)
        icon:render()
    end

    local textX = iconX + iconW + padX
    local maxTextW = math.max(0, cellX + cellW - padX - textX)
    local columnCenterX = textX + maxTextW * 0.5
    local currentNumSize = (cell.numStr and #cell.numStr >= 5) and (numTextSize * 0.93) or numTextSize
    local numCol = cell.color or {0.98, 0.98, 0.98, 0.98}
    local grayCol = (RHM_UIColors and RHM_UIColors.GRAY) or {0.65, 0.68, 0.72, 1.0}

    -- EN: Bold value and its unit on one line, shrunk to the column and centred in it; valY nil centres the line in the cell
    -- UA: Значення та одиниця в рядку по центру колонки; valY nil центрує рядок у комірці
    local function renderValueLine(baseValSize, baseUnitSize, valY)
        local hasUnit = cell.unitStr and cell.unitStr ~= ""
        setTextBold(true)
        local rawValW = rhm_getTextWidth(baseValSize, cell.numStr)
        setTextBold(false)
        local rawUnitW = hasUnit and rhm_getTextWidth(baseUnitSize, cell.unitStr) or 0
        local unitSpacing = hasUnit and partSpacingX or 0
        local lineScale = calcFitScale(rawValW + unitSpacing + rawUnitW, maxTextW)
        local valSize = baseValSize * lineScale
        local valW = rawValW * lineScale
        local lineX = columnCenterX - (rawValW + unitSpacing + rawUnitW) * lineScale * 0.5
        valY = valY or (cellY + (cellH - valSize) * 0.50 + 0.0008 * self.uiScale)

        setTextBold(true)
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextColor(numCol[1], numCol[2], numCol[3], numCol[4] or 0.98)
        renderText(lineX, valY, valSize, cell.numStr)
        if hasUnit then
            setTextBold(false)
            setTextColor(0.74, 0.78, 0.82, 0.92)
            renderText(lineX + valW + unitSpacing * lineScale, valY + 0.0006 * self.uiScale, baseUnitSize * lineScale, cell.unitStr)
        end
        return lineX, valW
    end

    local numX, actualNumW
    if layoutMode == 2 then
        -- ══════════════════════════════════════════════════════════════
        -- VARIANT 2: Precision Farming Card (Micro-header top, value bottom)
        -- ══════════════════════════════════════════════════════════════
        local hdrText = cell.headerStr or self:getCellHeader(cell.iconName)
        local badgeText = cell.headerBadge
        local hasBadge = badgeText and badgeText ~= ""
        local baseHdrSize = unitTextSize * 0.95

        setTextBold(true)
        local rawHdrW = rhm_getTextWidth(baseHdrSize, hdrText)
        local rawBdgW = hasBadge and rhm_getTextWidth(baseHdrSize, badgeText) or 0
        local bdgSpacing = hasBadge and partSpacingX or 0
        local hdrScale = calcFitScale(rawHdrW + bdgSpacing + rawBdgW, maxTextW)
        local hdrSize = baseHdrSize * hdrScale
        local hdrX = columnCenterX - (rawHdrW + bdgSpacing + rawBdgW) * hdrScale * 0.5

        local hdrY = cellY + cellH * 0.60
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextColor(0.68, 0.72, 0.78, 0.90)
        renderText(hdrX, hdrY, hdrSize, hdrText)

        if hasBadge then
            local bdgCol = cell.headerBadgeColor or {0.68, 0.72, 0.78, 0.90}
            setTextColor(bdgCol[1], bdgCol[2], bdgCol[3], bdgCol[4] or 0.95)
            renderText(hdrX + (rawHdrW + bdgSpacing) * hdrScale, hdrY, hdrSize, badgeText)
        end

        numX, actualNumW = renderValueLine(currentNumSize * 0.98, unitTextSize * 1.05, cellY + cellH * 0.17)

    else
        -- ══════════════════════════════════════════════════════════════
        -- VARIANT 1: OEM Modern Terminal (Inline units, fixed baseline)
        -- ══════════════════════════════════════════════════════════════
        local hasSub = (cell.subStr and cell.subStr ~= "")
        if hasSub then
            -- Two tiers: Value on top, subStr on bottom
            numX, actualNumW = renderValueLine(currentNumSize * 0.98, unitTextSize * 1.05, cellY + cellH * 0.48)

            local baseSubSize = unitTextSize * 0.92
            local subY = cellY + cellH * 0.16

            if cell.rankColor and cell.subStr:sub(1, 1) == "[" and cell.subStr:find("%]") and cell.subStr:find("%s") then
                local closeIdx = cell.subStr:find("%]")
                local rkPart = cell.subStr:sub(1, closeIdx)
                local restPart = cell.subStr:sub(closeIdx + 1):match("^%s*(.-)$") or ""
                setTextBold(true)
                local rawRkW = rhm_getTextWidth(baseSubSize, rkPart)
                setTextBold(false)
                local rawRestW = rhm_getTextWidth(baseSubSize, restPart)
                local subScale = calcFitScale(rawRkW + partSpacingX + rawRestW, maxTextW)
                local subSize = baseSubSize * subScale
                local subX = columnCenterX - (rawRkW + partSpacingX + rawRestW) * subScale * 0.5

                setTextBold(true)
                setTextColor(cell.rankColor[1], cell.rankColor[2], cell.rankColor[3], 1.0)
                renderText(subX, subY, subSize, rkPart)

                setTextBold(false)
                setTextColor(grayCol[1], grayCol[2], grayCol[3], 0.90)
                renderText(subX + (rawRkW + partSpacingX) * subScale, subY, subSize, restPart)
            else
                local sc = cell.subColor or {grayCol[1], grayCol[2], grayCol[3], 0.90}
                setTextBold(cell.subColor ~= nil and cell.subStr:sub(1, 1) == "[")
                local rawSubW = rhm_getTextWidth(baseSubSize, cell.subStr)
                local subScale = calcFitScale(rawSubW, maxTextW)
                setTextColor(sc[1], sc[2], sc[3], sc[4] or 0.95)
                renderText(columnCenterX - rawSubW * subScale * 0.5, subY, baseSubSize * subScale, cell.subStr)
            end
        else
            -- Single tier: Bold value + unit vertically centered
            numX, actualNumW = renderValueLine(currentNumSize * 1.04, unitTextSize * 1.15, nil)
        end

    end

    -- Dynamic Colored Underline Indicator (exact PF style: centered under the value, strictly contained in its column)
    if cell.indicatorColor then
        local indH = 0.0020 * self.uiScale
        local indY = cellY + 0.0025 * self.uiScale
        -- EN: At least 27 px wide (1920 x 1080 reference)
        -- UA: Щонайменше 27 px завширшки (еталон 1920 x 1080)
        local indW = math.min(maxTextW, math.max(getNormalizedScreenValues(27 * self.uiScale, 0), actualNumW))
        local indX = math.max(textX, math.min(textX + maxTextW - indW, numX + (actualNumW - indW) * 0.5))
        local c = cell.indicatorColor
        self:drawRect(indX, indY, indW, indH, c[1], c[2], c[3], c[4] or 0.95)
    end
end

function RHMDraggableHUD:buildActiveCells()
    local cells = {}
    local hudStyle = (self.settings and self.settings.hudStyle) or 2
    local unitSystem = (RHM_UnitConverter and RHM_UnitConverter.getActiveSystem and RHM_UnitConverter.getActiveSystem()) or (self.settings and self.settings.unitSystem) or 1
    local fruitType = nil
    if self.vehicle and self.vehicle.spec_combine then
        fruitType = self.vehicle.spec_combine.lastValidInputFruitType
    end

    local machineType = nil
    local packageLevel = 1
    if self.vehicle and self.vehicle.spec_rhm_Combine then
        machineType = self.vehicle.spec_rhm_Combine.machineType
        packageLevel = self.vehicle.spec_rhm_Combine.packageLevel or 1
    end
    local isStrictTier = (not self.settings) or (self.settings.tierProgressionMode ~= 2)
    local hasEarlyClog = (not isStrictTier) or (packageLevel >= 2)
    local hasTelemetryT3 = (not isStrictTier) or (packageLevel >= 3)

    local farmId = (self.vehicle and self.vehicle.getOwnerFarmId and self.vehicle:getOwnerFarmId()) or 1
    local trip = (self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.trip)
    local hasTripData = trip and ((trip.harvestedLiters or 0) > 0 or (trip.harvestedAreaHa or 0) > 0.001 or (trip.sessionDuration or 0) > 0)
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local machineKey = self.vehicle and RHM_HarvestTracker.getMachineKey(self.vehicle)
    if (not hasTripData) and tracker and self.vehicle then
        local farm = tracker:getFarmData(farmId)
        local mTrip = nil
        if farm and farm.combineTrips then
            mTrip = farm.combineTrips[machineKey]
        end
        if mTrip then
            trip = mTrip
        elseif self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.trip then
            trip = self.vehicle.spec_rhm_Combine.trip
        elseif farm and farm.currentTrip and (machineKey ~= nil and farm.currentTrip.lastMachineKey == machineKey) then
            trip = farm.currentTrip
        end
        if trip and self.vehicle and self.vehicle.spec_rhm_Combine then
            self.vehicle.spec_rhm_Combine.trip = trip
        end
    end

    local function rhm_getLocalizedUnit(unitKey)
        if not unitKey or unitKey == "" then return "" end
        local lang = g_languageShort or (g_i18n and g_i18n.languageShort) or "en"
        if lang == "uk" then
            if unitKey == "t/ha" then return "т/га"
            elseif unitKey == "t/h" then return "т/год"
            elseif unitKey == "ha/h" then return "га/год"
            elseif unitKey == "km/h" then return "км/год"
            elseif unitKey == "kg/s" then return "кг/с"
            elseif unitKey == "lbs/s" then return "фунт/с"
            elseif unitKey == "bu/min" then return "буш/хв"
            elseif unitKey == "bu/h" then return "буш/год"
            elseif unitKey == "bu/ac" then return "буш/акр"
            elseif unitKey == "ac/h" then return "акр/год"
            elseif unitKey == "t" then return "т"
            elseif unitKey == "ha" then return "га"
            elseif unitKey == "ac" then return "акр"
            elseif unitKey == "bu" then return "буш"
            elseif unitKey == "kL" then return "кЛ"
            elseif unitKey == "L" then return "л"
            elseif unitKey == "h" then return "год"
            elseif unitKey == "min" then return "хв"
            elseif unitKey == "HP" then return "к.с."
            end
        elseif lang == "ru" then
            if unitKey == "t/ha" then return "т/га"
            elseif unitKey == "t/h" then return "т/ч"
            elseif unitKey == "ha/h" then return "га/ч"
            elseif unitKey == "km/h" then return "км/ч"
            elseif unitKey == "kg/s" then return "кг/с"
            elseif unitKey == "lbs/s" then return "фунт/с"
            elseif unitKey == "bu/min" then return "буш/мин"
            elseif unitKey == "bu/h" then return "буш/ч"
            elseif unitKey == "bu/ac" then return "буш/акр"
            elseif unitKey == "ac/h" then return "акр/ч"
            elseif unitKey == "t" then return "т"
            elseif unitKey == "ha" then return "га"
            elseif unitKey == "ac" then return "акр"
            elseif unitKey == "bu" then return "буш"
            elseif unitKey == "kL" then return "кЛ"
            elseif unitKey == "L" then return "л"
            elseif unitKey == "h" then return "ч"
            elseif unitKey == "min" then return "мин"
            elseif unitKey == "HP" then return "л.с."
            end
        end
        if unitKey == "t/h" and g_i18n and g_i18n:hasText("rhm_unit_t_per_hour") then
            return g_i18n:getText("rhm_unit_t_per_hour")
        elseif unitKey == "ha/h" and g_i18n and g_i18n:hasText("rhm_unit_ha_per_hour") then
            return g_i18n:getText("rhm_unit_ha_per_hour")
        end
        return unitKey
    end

    local function rhm_getText(key, fallback)
        if key and g_i18n and g_i18n:hasText(key) then
            return g_i18n:getText(key)
        end
        return fallback or ""
    end

    local tripRank = nil
    local tripRankColor = nil
    local tripLossSubStr = nil
    local tripHarvestSubStr = nil
    local tripAreaSubStr = nil
    local tripAreaHa = (trip and trip.harvestedAreaHa) or 0
    local tripLiters = (trip and trip.harvestedLiters) or 0
    local tripMassKg = (trip and trip.harvestedMassKg) or (tripLiters * 0.75)
    local tripTons = tripMassKg * 0.001
    local tripDuration = (trip and trip.sessionDuration) or 0

    if trip and tripLiters > 0 then
        local rk = trip.efficiencyRank or "A"
        tripRank = rk
        tripRankColor = (RHM_UIColors and RHM_UIColors.getRankColor and RHM_UIColors.getRankColor(rk)) or {0.61, 0.85, 0.15, 1.0}

        local totalBio = tripLiters + (trip.lostLiters or 0)
        local tripLossPct = (totalBio > 0) and (((trip.lostLiters or 0) / totalBio) * 100.0) or 0
        tripLossSubStr = string.format("[%s] %.1f%%", rk, tripLossPct)

        if RHM_UnitConverter and RHM_UnitConverter.convertMass then
            local val, suffix = RHM_UnitConverter.convertMass(tripTons, unitSystem, fruitType, tripLiters)
            local locSuffix = rhm_getLocalizedUnit(suffix)
            if suffix == "bu" then
                tripHarvestSubStr = string.format("%.0f %s", val, locSuffix)
            else
                tripHarvestSubStr = string.format("%.1f %s", val, locSuffix)
            end
        else
            tripHarvestSubStr = string.format("%.1f %s", tripTons, rhm_getLocalizedUnit("t"))
        end

        if tripAreaHa > 0.005 then
            if RHM_UnitConverter and RHM_UnitConverter.convertArea then
                local val, suffix = RHM_UnitConverter.convertArea(tripAreaHa, unitSystem)
                local locSuffix = rhm_getLocalizedUnit(suffix)
                tripAreaSubStr = string.format("%.1f %s", val, locSuffix)
            else
                tripAreaSubStr = string.format("%.1f %s", tripAreaHa, rhm_getLocalizedUnit("ha"))
            end
        end
    end

    local grayCol = (RHM_UIColors and RHM_UIColors.GRAY) or {0.65, 0.68, 0.72, 1.0}
    local d = self.displayData or self.data

    -- ── 1. Cell 1: Engine Load (% <-> HP) ───────────────────────────
    if self.settings.showLoad == false then
        table.insert(cells, {
            iconName = "load",
            headerStr = rhm_getText("rhm_hud_hdr_load", "LOAD"),
            numStr = "--",
            unitStr = "OFF",
            color = grayCol
        })
    else
        local loadVal = d.load or 0
        local loadColor, indColor = self:getLoadColors(loadVal)
        local cState = d.clogState or 0
        local cLevel = d.clogLevel or 0
        local isClogRev = (d.isClogReversing or 0) > 0
        local clogBadge = nil
        local clogBadgeColor = nil
        local clogSubStr = nil

        if isClogRev and cLevel > 0 then
            local revTxt = rhm_getText("rhm_hud_clog_rev", "REV")
            clogBadge = string.format("%s %.0f%%", revTxt, cLevel)
            clogBadgeColor = {0.98, 0.80, 0.20, 1.0}
            clogSubStr = clogBadge
        elseif cState == 3 then
            clogBadge = rhm_getText("rhm_hud_clog_jam", "JAMMED")
            clogBadgeColor = {0.96, 0.24, 0.24, 1.0}
            loadColor = clogBadgeColor
            indColor = clogBadgeColor
            clogSubStr = clogBadge
        elseif cState == 2 then
            local blinkOn = ((math.floor((g_time or 0) / 350)) % 2) == 0
            local slipTxt = rhm_getText("rhm_hud_clog_slip", "SLIP")
            clogBadge = string.format("%s %.0f%%", slipTxt, cLevel)
            clogBadgeColor = blinkOn and {0.98, 0.35, 0.20, 1.0} or {0.98, 0.75, 0.18, 1.0}
            loadColor = clogBadgeColor
            indColor = clogBadgeColor
            clogSubStr = clogBadge
        elseif (cState == 1 or cLevel >= 15) and hasEarlyClog then
            local slugTxt = rhm_getText("rhm_hud_clog_slug", "CLOG")
            clogBadge = string.format("%s %.0f%%", slugTxt, cLevel)
            clogBadgeColor = {0.98, 0.72, 0.18, 1.0}
            clogSubStr = clogBadge
        end

        local mode1 = self.displayModes.cell1 or "load"
        if mode1 == "loadHp" then
            local calc = self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.loadCalculator
            local effHp = (d.effectiveHp and d.effectiveHp > 0 and d.effectiveHp) or (calc and calc.lastEffectiveHp)
                or (calc and calc:getEnginePowerHp(self.vehicle)) or 0
            local locHp = rhm_getLocalizedUnit("HP")
            if effHp > 10 then
                local curHp = (loadVal / 100.0) * effHp
                table.insert(cells, {
                    iconName = "load",
                    headerStr = rhm_getText("rhm_hud_hdr_power", "POWER"),
                    headerBadge = clogBadge,
                    headerBadgeColor = clogBadgeColor,
                    numStr = string.format("%.0f", curHp),
                    unitStr = locHp,
                    subStr = clogSubStr or string.format("/ %.0f max", effHp),
                    subColor = clogBadgeColor or grayCol,
                    color = loadColor,
                    indicatorColor = indColor
                })
            else
                table.insert(cells, {
                    iconName = "load",
                    headerStr = rhm_getText("rhm_hud_hdr_load", "LOAD"),
                    headerBadge = clogBadge,
                    headerBadgeColor = clogBadgeColor,
                    numStr = string.format("%.0f%%", loadVal),
                    unitStr = "",
                    subStr = clogSubStr,
                    subColor = clogBadgeColor,
                    color = loadColor,
                    indicatorColor = indColor
                })
            end
        else
            table.insert(cells, {
                iconName = "load",
                headerStr = rhm_getText("rhm_hud_hdr_load", "LOAD"),
                headerBadge = clogBadge,
                headerBadgeColor = clogBadgeColor,
                numStr = string.format("%.0f%%", loadVal),
                unitStr = "",
                subStr = clogSubStr,
                subColor = clogBadgeColor,
                color = loadColor,
                indicatorColor = indColor
            })
        end
    end

    -- ── 2. Cell 2: Speed OR Crop Loss ──────────────────────────────
    local isCropLossEnabled = (self.settings and self.settings.enableCropLoss ~= false)
    local hasLossSensor = ((not isStrictTier) or (packageLevel >= 2)) and (machineType ~= "forage" and machineType ~= "cotton")
    local canShowLoss = hasLossSensor and isCropLossEnabled and (self.settings and self.settings.showCropLoss ~= false)

    local canShowSpeed = (not self.settings) or (self.settings.showSpeed ~= false)
    local mode2 = self.displayModes.cell2 or "loss"
    if mode2 == "loss" and not canShowLoss then
        mode2 = "speed"
    elseif mode2 ~= "loss" and mode2 ~= "speed" then
        mode2 = canShowLoss and "loss" or "speed"
    end

    if mode2 == "loss" then
        local lossVal = d.cropLoss or 0
        local lossStr = (lossVal > 0.05) and string.format("%.1f%%", lossVal) or "0.0%"
        local lossColor, indColor = self:getLossColors(lossVal)
        table.insert(cells, {
            iconName = "loss",
            headerStr = rhm_getText("rhm_hud_hdr_loss", "LOSS"),
            headerBadge = tripRank and string.format("[%s]", tripRank) or nil,
            headerBadgeColor = tripRankColor,
            numStr = lossStr,
            unitStr = "",
            subStr = tripLossSubStr,
            rankColor = tripRankColor,
            color = lossColor,
            indicatorColor = indColor
        })
    elseif not canShowSpeed then
        table.insert(cells, {
            iconName = "speed",
            headerStr = rhm_getText("rhm_hud_hdr_speed", "SPEED"),
            numStr = "--",
            unitStr = "OFF",
            color = grayCol
        })
    else
        local curSpeed = d.speed or 0
        local targetSpeed = (d.recommendedSpeed and d.recommendedSpeed > 0) and d.recommendedSpeed or (d.targetSpeed or 0)
        local dispSpeed = curSpeed
        local speedUnit = "km/h"
        if RHM_UnitConverter then
            dispSpeed, speedUnit = RHM_UnitConverter.convertSpeed(curSpeed, unitSystem)
        end
        local locSpeedUnit = rhm_getLocalizedUnit(speedUnit)
        local unitText = locSpeedUnit
        local subText = nil
        local targetBadge = nil
        if targetSpeed and targetSpeed > 0.5 then
            local dispTarget = targetSpeed
            if RHM_UnitConverter then
                dispTarget = RHM_UnitConverter.convertSpeed(targetSpeed, unitSystem)
            end
            subText = string.format("-> %.1f %s", dispTarget, locSpeedUnit)
            targetBadge = string.format("-> %.1f", dispTarget)
        end
        table.insert(cells, {
            iconName = "speed",
            headerStr = rhm_getText("rhm_hud_hdr_speed", "SPEED"),
            headerBadge = targetBadge,
            headerBadgeColor = grayCol,
            numStr = string.format("%.1f", dispSpeed),
            unitStr = unitText,
            subStr = subText,
            subColor = grayCol,
            color = {0.98, 0.98, 0.98, 1.0}
        })
    end

    -- ── 3. Cell 3: Moisture (Compact: Moisture <-> Weed; Expanded: Moisture)
    local isWeedLoadEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWeedLoad ~= false)
    local areWeedsInGame = (g_currentMission and g_currentMission.missionInfo and g_currentMission.missionInfo.weedsEnabled ~= false)
    local canShowWeeds = isWeedLoadEnabled and areWeedsInGame and (self.settings and self.settings.showWeeds ~= false)
    local canShowMoisture = (self.settings and self.settings.showMoisture ~= false and self.settings.enableMoisture ~= false)

    if hudStyle == 1 then
        -- Compact Mode: Cell 3 toggles between moisture and weed
        local mode3 = self.displayModes.cell3 or "moisture"
        if mode3 == "weed" and not canShowWeeds then
            mode3 = "moisture"
        elseif mode3 == "moisture" and not canShowMoisture then
            mode3 = canShowWeeds and "weed" or "moisture"
        end

        if not hasTelemetryT3 then
            local hdrKey = (mode3 == "weed") and "rhm_hud_hdr_weed" or "rhm_hud_hdr_moisture"
            local hdrDef = (mode3 == "weed") and "WEED" or "MOISTURE"
            table.insert(cells, {
                iconName = (mode3 == "weed") and "weed" or "moisture",
                headerStr = rhm_getText(hdrKey, hdrDef),
                numStr = "--",
                unitStr = "[T3]",
                color = grayCol
            })
        elseif mode3 == "weed" then
            local wVal = (d.weedRatio or 0) * 100
            local valStr = (wVal <= 0.05) and "0.0%" or string.format("%.1f%%", wVal)
            local whiteCol = (RHM_UIColors and RHM_UIColors.WHITE) or {1.0, 1.0, 1.0, 1.0}
            local greenCol = (RHM_UIColors and RHM_UIColors.GREEN) or {0.61, 0.85, 0.15, 1.0}
            local yellowCol = (RHM_UIColors and RHM_UIColors.YELLOW) or {0.95, 0.85, 0.12, 1.0}
            local redCol = (RHM_UIColors and RHM_UIColors.RED) or {0.96, 0.22, 0.20, 1.0}

            local textColor = whiteCol
            local indColor = greenCol
            if wVal > 20 then
                textColor = redCol
                indColor = redCol
            elseif wVal > 5 then
                textColor = whiteCol
                indColor = yellowCol
            end
            table.insert(cells, {
                iconName = "weed",
                headerStr = rhm_getText("rhm_hud_hdr_weed", "WEED"),
                numStr = valStr,
                unitStr = "",
                color = textColor,
                indicatorColor = indColor
            })
        elseif not canShowMoisture then
            table.insert(cells, {
                iconName = "moisture",
                headerStr = rhm_getText("rhm_hud_hdr_moisture", "MOISTURE"),
                numStr = "--",
                unitStr = "OFF",
                color = grayCol
            })
        else
            local vData = self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.data
            local mVal = d.moisture or 0
            local mLimit = (vData and vData.moistureLimit and vData.moistureLimit > 0) and vData.moistureLimit or 14.5
            local mMinDry = (vData and vData.moistureMinDry) or 0.0
            local mMode = (vData and vData.moistureMode) or "grain"
            local soilState = (vData and vData.soilState) or "optimal"
            local strawRatio = (vData and vData.strawWetnessRatio) or 0.0
            local valStr = (mVal <= 0.1) and "--" or string.format("%.1f%%", mVal)
            local mUnit = ""
            local mColor = {0.98, 0.98, 0.98, 1.0}
            local indColor = nil
            if mVal > 0.1 then
                if mMode == "soil" then
                    if soilState == "frozen" then
                        mUnit = "ICE"
                        mColor = {0.50, 0.88, 1.0, 1.0}
                        indColor = {0.42, 0.86, 1.0, 0.95}
                    elseif mVal > (mLimit + 6.0) then
                        mUnit = "SOIL"
                        mColor = {0.95, 0.28, 0.28, 1.0}
                        indColor = {0.95, 0.28, 0.28, 1.0}
                    elseif mVal > mLimit then
                        mUnit = "SOIL"
                        mColor = {0.98, 0.75, 0.20, 1.0}
                        indColor = {0.95, 0.80, 0.20, 0.95}
                    elseif mMinDry > 0 and mVal < mMinDry then
                        mUnit = "SOIL"
                        mColor = {0.98, 0.56, 0.16, 1.0}
                        indColor = {0.98, 0.56, 0.16, 0.95}
                    else
                        mUnit = "SOIL"
                        mColor = {0.45, 0.80, 0.98, 1.0}
                        indColor = {0.35, 0.75, 0.98, 0.95}
                    end
                else
                    if strawRatio >= 0.45 and mVal <= (mLimit + 0.5) then
                        mUnit = "DEW"
                    end
                    if mVal > (mLimit + 4.0) then
                        mColor = {0.95, 0.28, 0.28, 1.0}
                        indColor = {0.95, 0.28, 0.28, 1.0}
                    elseif mVal > mLimit or strawRatio >= 0.45 then
                        mColor = {0.98, 0.75, 0.20, 1.0}
                        indColor = {0.95, 0.80, 0.20, 0.95}
                    elseif mMinDry > 0 and mVal < mMinDry then
                        mUnit = "DRY"
                        mColor = {0.98, 0.56, 0.16, 1.0}
                        indColor = {0.98, 0.56, 0.16, 0.95}
                    else
                        mColor = {0.45, 0.80, 0.98, 1.0}
                        indColor = {0.35, 0.75, 0.98, 0.95}
                    end
                end
            end
            table.insert(cells, {
                iconName = "moisture",
                headerStr = rhm_getText("rhm_hud_hdr_moisture", "MOISTURE"),
                numStr = valStr,
                unitStr = mUnit,
                color = mColor,
                indicatorColor = indColor
            })
        end

    else
        -- Expanded Mode: Cell 3 is Dedicated Moisture
        if not canShowMoisture then
            table.insert(cells, {
                iconName = "moisture",
                headerStr = rhm_getText("rhm_hud_hdr_moisture", "MOISTURE"),
                numStr = "--",
                unitStr = "OFF",
                color = grayCol
            })
        elseif not hasTelemetryT3 then
            table.insert(cells, {
                iconName = "moisture",
                headerStr = rhm_getText("rhm_hud_hdr_moisture", "MOISTURE"),
                numStr = "--",
                unitStr = "[T3]",
                color = grayCol
            })
        else
            local vData = self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.data
            local mVal = d.moisture or 0
            local mLimit = (vData and vData.moistureLimit and vData.moistureLimit > 0) and vData.moistureLimit or 14.5
            local mMinDry = (vData and vData.moistureMinDry) or 0.0
            local mMode = (vData and vData.moistureMode) or "grain"
            local soilState = (vData and vData.soilState) or "optimal"
            local strawRatio = (vData and vData.strawWetnessRatio) or 0.0
            local valStr = (mVal <= 0.1) and "--" or string.format("%.1f%%", mVal)
            local mUnit = ""
            local mColor = {0.98, 0.98, 0.98, 1.0}
            local indColor = nil
            local statusStr = ""
            if mVal > 0.1 then
                if mMode == "soil" then
                    if soilState == "frozen" then
                        mUnit = "ICE"
                        mColor = {0.50, 0.88, 1.0, 1.0}
                        indColor = {0.42, 0.86, 1.0, 0.95}
                        statusStr = "FROZEN"
                    elseif mVal > (mLimit + 6.0) then
                        mUnit = "SOIL"
                        mColor = {0.95, 0.28, 0.28, 1.0}
                        indColor = {0.95, 0.28, 0.28, 1.0}
                        statusStr = "MUD"
                    elseif mVal > mLimit then
                        mUnit = "SOIL"
                        mColor = {0.98, 0.75, 0.20, 1.0}
                        indColor = {0.95, 0.80, 0.20, 0.95}
                        statusStr = "STICKY"
                    elseif mMinDry > 0 and mVal < mMinDry then
                        mUnit = "SOIL"
                        mColor = {0.98, 0.56, 0.16, 1.0}
                        indColor = {0.98, 0.56, 0.16, 0.95}
                        statusStr = "DRY"
                    else
                        mUnit = "SOIL"
                        mColor = {0.45, 0.80, 0.98, 1.0}
                        indColor = {0.35, 0.75, 0.98, 0.95}
                        statusStr = "OPT"
                    end
                else
                    if strawRatio >= 0.45 and mVal <= (mLimit + 0.5) then
                        mUnit = "DEW"
                    end
                    if mVal > (mLimit + 4.0) then
                        mColor = {0.95, 0.28, 0.28, 1.0}
                        indColor = {0.95, 0.28, 0.28, 1.0}
                        statusStr = "WET"
                    elseif mVal > mLimit then
                        mColor = {0.98, 0.75, 0.20, 1.0}
                        indColor = {0.95, 0.80, 0.20, 0.95}
                        statusStr = "DAMP"
                    elseif strawRatio >= 0.45 then
                        mColor = {0.98, 0.75, 0.20, 1.0}
                        indColor = {0.95, 0.80, 0.20, 0.95}
                        statusStr = "DEW"
                    elseif mMinDry > 0 and mVal < mMinDry then
                        mColor = {0.98, 0.56, 0.16, 1.0}
                        indColor = {0.98, 0.56, 0.16, 0.95}
                        statusStr = "DRY"
                    else
                        mColor = {0.45, 0.80, 0.98, 1.0}
                        indColor = {0.35, 0.75, 0.98, 0.95}
                        statusStr = "OPT"
                    end
                end
            end
            local isStatusMode = (self.displayModes.cell3 == "moistureStatus" and mVal > 0.1)
            local badgeStr = isStatusMode and string.format("[%s]", statusStr) or nil
            table.insert(cells, {
                iconName = "moisture",
                headerStr = rhm_getText("rhm_hud_hdr_moisture", "MOISTURE"),
                headerBadge = badgeStr,
                headerBadgeColor = mColor,
                numStr = valStr,
                unitStr = mUnit,
                subStr = badgeStr,
                subColor = mColor,
                color = mColor,
                indicatorColor = indColor
            })

        end
    end

    -- ── 4. Cell 4: Compact Mode: Production; Expanded Mode: Weeds ───
    if hudStyle == 1 then
        -- Compact Mode: Cycle Yield <-> Throughput <-> Work Rate
        local mode4 = self.displayModes.cell4 or "yield"
        if mode4 == "hectaresPerHour" then
            local haVal = d.hectaresPerHour or 0
            local dispArea = haVal
            local areaUnit = "ha/h"
            if RHM_UnitConverter and RHM_UnitConverter.convertArea then
                local areaVal, areaSuffix = RHM_UnitConverter.convertArea(haVal, unitSystem)
                dispArea = areaVal
                areaUnit = areaSuffix .. "/h"
            end
            local isStationary = (d.speed or 0) < 0.5
            local valStr = (isStationary or dispArea <= 0.05) and "0.0" or string.format("%.1f", dispArea)
            local locAreaUnit = rhm_getLocalizedUnit(areaUnit)
            table.insert(cells, {
                iconName = "area_rate",
                headerStr = rhm_getText("rhm_hud_hdr_area_rate", "WORK RATE"),
                headerBadge = "[LIVE]",
                headerBadgeColor = {0.35, 0.75, 0.98, 0.95},
                numStr = valStr,
                unitStr = locAreaUnit,
                subStr = "[LIVE]",
                subColor = {0.35, 0.75, 0.98, 0.95},
                color = {0.98, 0.98, 0.98, 1.0}
            })
        elseif mode4 == "avgHectaresPerHour" then
            local avgHa = 0
            if tripAreaHa > 0.005 and tripDuration > 10 then
                avgHa = tripAreaHa / (tripDuration / 3600.0)
            end
            local dispAvg = avgHa
            local areaUnit = "ha/h"
            if RHM_UnitConverter and RHM_UnitConverter.convertArea then
                local areaVal, areaSuffix = RHM_UnitConverter.convertArea(avgHa, unitSystem)
                dispAvg = areaVal
                areaUnit = areaSuffix .. "/h"
            end
            local valStr = (avgHa <= 0.05) and "0.0" or string.format("%.1f", dispAvg)
            local locAreaUnit = rhm_getLocalizedUnit(areaUnit)
            table.insert(cells, {
                iconName = "area_rate",
                headerStr = rhm_getText("rhm_hud_hdr_area_rate", "WORK RATE"),
                headerBadge = "[AVG]",
                headerBadgeColor = {0.95, 0.85, 0.12, 1.0},
                numStr = valStr,
                unitStr = locAreaUnit,
                subStr = "[AVG]",
                subColor = {0.95, 0.85, 0.12, 1.0},
                color = {0.98, 0.98, 0.98, 1.0}
            })
        elseif mode4 == "tonPerHour" then
            if not hasTelemetryT3 then
                table.insert(cells, {
                    iconName = "productivity",
                    headerStr = rhm_getText("rhm_hud_hdr_throughput", "THROUGHPUT"),
                    numStr = "--",
                    unitStr = "[T3]",
                    color = grayCol
                })
            else
                local prodVal = d.tonPerHour or 0
                local isStationary = (d.speed or 0) < 0.5
                local valStr, suffixStr
                if RHM_UnitConverter and RHM_UnitConverter.convertProductivity then
                    local val, suffix = RHM_UnitConverter.convertProductivity(prodVal, unitSystem, fruitType, d.litersPerHour)
                    valStr = (isStationary or prodVal <= 0.05) and "0.0" or string.format("%.1f", val)
                    suffixStr = suffix or "t/h"
                else
                    valStr = (isStationary or prodVal <= 0.05) and "0.0" or string.format("%.1f", prodVal)
                    suffixStr = "t/h"
                end
                local locProdUnit = rhm_getLocalizedUnit(suffixStr)
                table.insert(cells, {
                    iconName = "productivity",
                    headerStr = rhm_getText("rhm_hud_hdr_throughput", "THROUGHPUT"),
                    numStr = valStr,
                    unitStr = locProdUnit,
                    subStr = tripHarvestSubStr,
                    color = {0.98, 0.98, 0.98, 1.0}
                })
            end
        else
            if not hasTelemetryT3 then
                table.insert(cells, {
                    iconName = "yield",
                    headerStr = rhm_getText("rhm_hud_hdr_yield", "YIELD"),
                    numStr = "--",
                    unitStr = "[T3]",
                    color = grayCol
                })
            else
                local yieldVal = d.yield or 0
                local valStr, suffixStr
                if RHM_UnitConverter and RHM_UnitConverter.convertYield then
                    local val, suffix = RHM_UnitConverter.convertYield(yieldVal, unitSystem, fruitType)
                    valStr = string.format("%.1f", val)
                    suffixStr = suffix or "t/ha"
                else
                    valStr = string.format("%.1f", yieldVal)
                    suffixStr = "t/ha"
                end
                local locYieldUnit = rhm_getLocalizedUnit(suffixStr)
                table.insert(cells, {
                    iconName = "yield",
                    headerStr = rhm_getText("rhm_hud_hdr_yield", "YIELD"),
                    numStr = valStr,
                    unitStr = locYieldUnit,
                    subStr = tripHarvestSubStr,
                    color = {0.98, 0.98, 0.98, 1.0}
                })
            end
        end

    else
        -- Expanded Mode: Cell 4 is Dedicated Weeds
        if not canShowWeeds then
            table.insert(cells, {
                iconName = "weed",
                headerStr = rhm_getText("rhm_hud_hdr_weed", "WEED"),
                numStr = "--",
                unitStr = "OFF",
                color = grayCol
            })
        elseif not hasTelemetryT3 then
            table.insert(cells, {
                iconName = "weed",
                headerStr = rhm_getText("rhm_hud_hdr_weed", "WEED"),
                numStr = "--",
                unitStr = "[T3]",
                color = grayCol
            })
        else
            local wVal = (d.weedRatio or 0) * 100
            local whiteCol = (RHM_UIColors and RHM_UIColors.WHITE) or {1.0, 1.0, 1.0, 1.0}
            local greenCol = (RHM_UIColors and RHM_UIColors.GREEN) or {0.61, 0.85, 0.15, 1.0}
            local yellowCol = (RHM_UIColors and RHM_UIColors.YELLOW) or {0.95, 0.85, 0.12, 1.0}
            local redCol = (RHM_UIColors and RHM_UIColors.RED) or {0.96, 0.22, 0.20, 1.0}

            local textColor = whiteCol
            local indColor = greenCol
            if wVal > 20 then
                textColor = redCol
                indColor = redCol
            elseif wVal > 5 then
                textColor = whiteCol
                indColor = yellowCol
            end

            local isDrag = (self.displayModes.cell4_weed == "weedDrag")
            local headerTitle = isDrag and rhm_getText("rhm_hud_hdr_weed_drag", "WEED DRAG") or rhm_getText("rhm_hud_hdr_weed", "WEED")
            local valStr
            local subStr = nil
            if isDrag then
                local dragPct = math.min(25.0, (d.weedRatio or 0) * 25.0)
                valStr = string.format("+%.1f%%", dragPct)
                subStr = "[DRAG]"
            else
                valStr = (wVal <= 0.05) and "0.0%" or string.format("%.1f%%", wVal)
            end

            table.insert(cells, {
                iconName = "weed",
                headerStr = headerTitle,
                headerBadge = isDrag and "[DRAG]" or nil,
                headerBadgeColor = textColor,
                numStr = valStr,
                unitStr = "",
                subStr = subStr,
                subColor = textColor,
                color = textColor,
                indicatorColor = indColor
            })
        end
    end

    -- ── If Compact Mode, we're done with 4 cells! ────────────────────
    if hudStyle == 1 then
        return cells
    end

    -- ══════════════════════════════════════════════════════════════════
    -- ── EXPANDED MODE: ROW 2 (CELLS 5 to 8) ──────────────────────────
    -- ══════════════════════════════════════════════════════════════════

    -- ── 5. Cell 5: Flow Rate / Caudal (kg/s <-> t/h) ────────────────
    if self.settings.showProductivity == false then
        table.insert(cells, {
            iconName = "productivity",
            headerStr = rhm_getText("rhm_hud_hdr_productivity", "FLOW RATE"),
            numStr = "--",
            unitStr = "OFF",
            color = grayCol
        })
    elseif not hasTelemetryT3 then
        table.insert(cells, {
            iconName = "productivity",
            headerStr = rhm_getText("rhm_hud_hdr_productivity", "FLOW RATE"),
            numStr = "--",
            unitStr = "[T3]",
            color = grayCol
        })
    else
        local tph = d.tonPerHour or 0
        local isStationary = (d.speed or 0) < 0.5
        local mode5 = self.displayModes.cell5 or "flowRate"

        if mode5 == "tonPerHour" then
            local val, suffix = RHM_UnitConverter.convertProductivity(tph, unitSystem, fruitType, d.litersPerHour)
            local valStr = (isStationary or tph <= 0.05) and "0.0" or string.format("%.1f", val)
            local unitLabel = rhm_getLocalizedUnit(suffix or "t/h")
            table.insert(cells, {
                iconName = "productivity",
                headerStr = rhm_getText("rhm_hud_hdr_throughput", "THROUGHPUT"),
                numStr = valStr,
                unitStr = unitLabel,
                color = {0.98, 0.98, 0.98, 1.0}
            })
        else
            local val, suffix = RHM_UnitConverter.convertFlowRate(tph, unitSystem, fruitType, d.litersPerHour)
            local valStr = (isStationary or tph <= 0.05) and "0.0" or string.format("%.1f", val)
            local unitLabel = rhm_getLocalizedUnit(suffix or "kg/s")
            table.insert(cells, {
                iconName = "productivity",
                headerStr = rhm_getText("rhm_hud_hdr_productivity", "FLOW RATE"),
                numStr = valStr,
                unitStr = unitLabel,
                color = {0.98, 0.98, 0.98, 1.0}
            })
        end
    end

    -- ── 6. Cell 6: Yield (Instantaneous <-> Session Average) ────────
    if self.settings.showYield == false then
        table.insert(cells, {
            iconName = "yield",
            headerStr = rhm_getText("rhm_hud_hdr_yield", "YIELD"),
            numStr = "--",
            unitStr = "OFF",
            color = grayCol
        })
    elseif not hasTelemetryT3 then
        table.insert(cells, {
            iconName = "yield",
            headerStr = rhm_getText("rhm_hud_hdr_yield", "YIELD"),
            numStr = "--",
            unitStr = "[T3]",
            color = grayCol
        })
    else
        local mode6 = self.displayModes.cell6 or "yield"
        if mode6 == "avgYield" then
            local sessionAvgYieldTha = (tripAreaHa > 0.005 and tripMassKg > 0) and ((tripMassKg * 0.001) / tripAreaHa) or 0
            local _, sampleSuffix = RHM_UnitConverter.convertYield(1.0, unitSystem, fruitType)
            local locYieldUnit = rhm_getLocalizedUnit(sampleSuffix or "t/ha")
            if sessionAvgYieldTha > 0.05 then
                local val, _ = RHM_UnitConverter.convertYield(sessionAvgYieldTha, unitSystem, fruitType)
                local valStr = string.format("%.1f", val)
                table.insert(cells, {
                    iconName = "yield",
                    headerStr = rhm_getText("rhm_hud_hdr_avg_yield", "AVG YIELD"),
                    headerBadge = "[AVG]",
                    headerBadgeColor = tripRankColor or grayCol,
                    numStr = valStr,
                    unitStr = locYieldUnit,
                    subStr = "[AVG]",
                    subColor = tripRankColor or {0.95, 0.85, 0.12, 1.0},
                    rankColor = tripRankColor,
                    color = {0.98, 0.98, 0.98, 1.0}
                })
            else
                table.insert(cells, {
                    iconName = "yield",
                    headerStr = rhm_getText("rhm_hud_hdr_avg_yield", "AVG YIELD"),
                    headerBadge = "[AVG]",
                    headerBadgeColor = grayCol,
                    numStr = "--",
                    unitStr = locYieldUnit,
                    subStr = "[AVG]",
                    subColor = grayCol,
                    color = grayCol
                })
            end
        else
            local yieldVal = d.yield or 0
            local val, suffix = RHM_UnitConverter.convertYield(yieldVal, unitSystem, fruitType)
            local valStr = string.format("%.1f", val)
            local unitLabel = rhm_getLocalizedUnit(suffix or "t/ha")
            table.insert(cells, {
                iconName = "yield",
                headerStr = rhm_getText("rhm_hud_hdr_yield", "YIELD"),
                numStr = valStr,
                unitStr = unitLabel,
                color = {0.98, 0.98, 0.98, 1.0}
            })
        end
    end

    -- ── 7. Cell 7: Area & Work Rate (Session Area <-> Live Rate <-> Avg Rate) ──────
    local mode7 = self.displayModes.cell7 or "area"
    if mode7 == "workRate" then
        local haVal = d.hectaresPerHour or 0
        local dispArea, areaSuffix = RHM_UnitConverter.convertArea(haVal, unitSystem)
        local isStationary = (d.speed or 0) < 0.5
        local valStr = (isStationary or haVal <= 0.05) and "0.0" or string.format("%.1f", dispArea)
        local unitLabel = rhm_getLocalizedUnit((areaSuffix or "ha") .. "/h")
        table.insert(cells, {
            iconName = "area_rate",
            headerStr = rhm_getText("rhm_hud_hdr_area_rate", "WORK RATE"),
            headerBadge = "[LIVE]",
            headerBadgeColor = {0.35, 0.75, 0.98, 0.95},
            numStr = valStr,
            unitStr = unitLabel,
            subStr = "[LIVE]",
            subColor = {0.35, 0.75, 0.98, 0.95},
            color = {0.98, 0.98, 0.98, 1.0}
        })
    elseif mode7 == "avgWorkRate" then
        local avgHa = 0
        if tripAreaHa > 0.005 and tripDuration > 10 then
            avgHa = tripAreaHa / (tripDuration / 3600.0)
        end
        local dispAvg, areaSuffix = RHM_UnitConverter.convertArea(avgHa, unitSystem)
        local valStr = (avgHa <= 0.05) and "0.0" or string.format("%.1f", dispAvg)
        local unitLabel = rhm_getLocalizedUnit((areaSuffix or "ha") .. "/h")
        table.insert(cells, {
            iconName = "area_rate",
            headerStr = rhm_getText("rhm_hud_hdr_area_rate", "WORK RATE"),
            headerBadge = "[AVG]",
            headerBadgeColor = {0.95, 0.85, 0.12, 1.0},
            numStr = valStr,
            unitStr = unitLabel,
            subStr = "[AVG]",
            subColor = {0.95, 0.85, 0.12, 1.0},
            color = {0.98, 0.98, 0.98, 1.0}
        })
    else
        local val, suffix = RHM_UnitConverter.convertArea(tripAreaHa, unitSystem)
        local locSuffix = rhm_getLocalizedUnit(suffix or "ha")
        local valStr = (tripAreaHa > 0.005) and string.format("%.1f", val) or "0.0"

        local badgePct = nil
        local fid = (trip and (trip.masterFieldId or trip.fieldId)) or 0
        local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
        if fid ~= 0 and tracker and tracker.getFieldHarvestProgress and tripAreaHa > 0.005 then
            local progressAreaHa = (tracker.getFieldCombinedHarvestedAreaHa and tracker:getFieldCombinedHarvestedAreaHa(farmId, fid, trip and trip.cropName, tripAreaHa)) or tripAreaHa
            local pct, effArea = tracker:getFieldHarvestProgress(farmId, fid, trip and trip.cropName, progressAreaHa)
            if effArea and effArea > 0.05 then
                badgePct = string.format("(%.0f%%)", math.min(100.0, pct or 0))
            end
        elseif fid > 0 and RHM_HarvestTracker and RHM_HarvestTracker.getFieldNominalAreaHa then
            local nomHa = RHM_HarvestTracker.getFieldNominalAreaHa(fid, nil, nil, farmId, trip and trip.cropName)
            if nomHa and nomHa > 0.05 and tripAreaHa > 0.005 then
                local pct = math.min(100.0, (tripAreaHa / nomHa) * 100.0)
                badgePct = string.format("(%.0f%%)", pct)
            end
        end

        table.insert(cells, {
            iconName = "field",
            headerStr = rhm_getText("rhm_hud_hdr_field", "AREA"),
            headerBadge = badgePct,
            headerBadgeColor = grayCol,
            numStr = valStr,
            unitStr = locSuffix,
            subStr = badgePct,
            subColor = grayCol,
            color = {0.98, 0.98, 0.98, 1.0}
        })
    end

    -- ── 8. Cell 8: Clean Harvested Mass (t <-> Volume kL <-> Time) ──
    local mode8 = self.displayModes.cell8 or "mass"
    if mode8 == "volume" then
        local valStr = ""
        local unitLabel = ""
        if tripLiters >= 1000 then
            valStr = string.format("%.1f", tripLiters / 1000)
            unitLabel = rhm_getLocalizedUnit("kL")
        else
            valStr = string.format("%.0f", tripLiters)
            unitLabel = rhm_getLocalizedUnit("L")
        end
        table.insert(cells, {
            iconName = "trip",
            headerStr = rhm_getText("rhm_hud_hdr_volume", "VOLUME"),
            numStr = valStr,
            unitStr = unitLabel,
            color = {0.98, 0.98, 0.98, 1.0}
        })
    elseif mode8 == "time" then
        local valStr = ""
        local unitLabel = ""
        if tripDuration >= 3600 then
            local hrs = math.floor(tripDuration / 3600)
            local mins = math.floor((tripDuration % 3600) / 60)
            valStr = string.format("%d:%02d", hrs, mins)
            unitLabel = rhm_getLocalizedUnit("h")
        else
            local mins = math.floor(tripDuration / 60)
            local secs = math.floor(tripDuration % 60)
            valStr = string.format("%02d:%02d", mins, secs)
            unitLabel = rhm_getLocalizedUnit("min")
        end
        table.insert(cells, {
            iconName = "history",
            headerStr = rhm_getText("rhm_hud_hdr_history", "WORK TIME"),
            numStr = valStr,
            unitStr = unitLabel,
            color = {0.98, 0.98, 0.98, 1.0}
        })
    else
        local val, suffix = RHM_UnitConverter.convertMass(tripTons, unitSystem, fruitType, tripLiters)
        local locSuffix = rhm_getLocalizedUnit(suffix or "t")
        local valStr = (tripTons > 0.01) and ((suffix == "bu") and string.format("%.0f", val) or string.format("%.1f", val)) or "0.0"
        table.insert(cells, {
            iconName = "trip",
            headerStr = rhm_getText("rhm_hud_hdr_trip", "TOTAL MASS"),
            numStr = valStr,
            unitStr = locSuffix,
            color = {0.98, 0.98, 0.98, 1.0}
        })
    end

    return cells
end

function RHMDraggableHUD:getLoadColors(load)
    local redCol = (RHM_UIColors and RHM_UIColors.RED) or {0.96, 0.22, 0.20, 1.0}
    local orangeCol = (RHM_UIColors and RHM_UIColors.ORANGE) or {0.98, 0.52, 0.10, 1.0}
    local yellowCol = (RHM_UIColors and RHM_UIColors.YELLOW) or {0.95, 0.85, 0.12, 1.0}
    local greenCol = (RHM_UIColors and RHM_UIColors.GREEN) or {0.61, 0.85, 0.15, 1.0}
    local whiteCol = (RHM_UIColors and RHM_UIColors.WHITE) or {1.0, 1.0, 1.0, 1.0}

    if load >= 105 then
        local pulse = 0.70 + 0.30 * math.sin((g_time or 0) * 0.012)
        local c = {redCol[1] * pulse, redCol[2] * pulse, redCol[3] * pulse, 1.0}
        return c, c
    elseif load >= 95 then
        return whiteCol, orangeCol
    elseif load >= 80 then
        return whiteCol, yellowCol
    else
        return whiteCol, greenCol
    end
end

function RHMDraggableHUD:getLossColors(loss)
    local redCol = (RHM_UIColors and RHM_UIColors.RED) or {0.96, 0.22, 0.20, 1.0}
    local orangeCol = (RHM_UIColors and RHM_UIColors.ORANGE) or {0.98, 0.52, 0.10, 1.0}
    local greenCol = (RHM_UIColors and RHM_UIColors.GREEN) or {0.61, 0.85, 0.15, 1.0}
    local whiteCol = (RHM_UIColors and RHM_UIColors.WHITE) or {1.0, 1.0, 1.0, 1.0}

    if loss > 3.0 then
        local pulse = 0.70 + 0.30 * math.sin((g_time or 0) * 0.012)
        local c = {redCol[1] * pulse, redCol[2] * pulse, redCol[3] * pulse, 1.0}
        return c, c
    elseif loss > 1.5 then
        return whiteCol, orangeCol
    else
        return whiteCol, greenCol
    end
end

function RHMDraggableHUD:isMouseOver(posX, posY)
    if not posX or not posY or not self.x or not self.y then return false end
    return posX >= self.x and posX <= (self.x + self.width) and
           posY >= self.y and posY <= (self.y + self.height)
end

function RHMDraggableHUD:saveDisplayModes()
    if not self.settings then return end
    self.settings.hudCellModes = self.settings.hudCellModes or {}
    for k, v in pairs(self.displayModes) do
        self.settings.hudCellModes[k] = v
    end
    if g_realisticHarvestManager and g_realisticHarvestManager.settingsManager then
        g_realisticHarvestManager.settingsManager:saveClientSettings(self.settings)
    end
end

function RHMDraggableHUD:resetDisplayModes()
    self.displayModes.cell1 = "load"
    self.displayModes.cell2 = "loss"
    self.displayModes.cell3 = "moisture"
    self.displayModes.cell4 = "yield"
    self.displayModes.cell4_weed = "weed"
    self.displayModes.cell5 = "flowRate"
    self.displayModes.cell6 = "yield"
    self.displayModes.cell7 = "area"
    self.displayModes.cell8 = "mass"
    self.cachedCells = nil
    self.displayTimer = 9999
end

function RHMDraggableHUD:handleCellClickCompact(clickedCol)
    local handled = false
    if clickedCol == 1 then
        local cur = self.displayModes.cell1 or "load"
        self.displayModes.cell1 = (cur == "load") and "loadHp" or "load"
        handled = true
    elseif clickedCol == 2 then
        local pkgLevel = (self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.packageLevel) or 1
        local mType = self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.machineType
        local isCropLossEnabled = (self.settings and self.settings.enableCropLoss ~= false)
        local isStrictTierClk = (not self.settings) or (self.settings.tierProgressionMode ~= 2)
        local canShowLoss = ((not isStrictTierClk) or (pkgLevel >= 2)) and (mType ~= "forage" and mType ~= "cotton") and isCropLossEnabled and (self.settings and self.settings.showCropLoss ~= false)

        local curMode = self.displayModes.cell2 or "loss"
        if curMode == "loss" then
            self.displayModes.cell2 = "speed"
        else
            self.displayModes.cell2 = canShowLoss and "loss" or "speed"
        end
        handled = true
    elseif clickedCol == 3 then
        local isWeedLoadEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableWeedLoad ~= false)
        local areWeedsInGame = (g_currentMission and g_currentMission.missionInfo and g_currentMission.missionInfo.weedsEnabled ~= false)
        local canShowWeeds = isWeedLoadEnabled and areWeedsInGame and (self.settings and self.settings.showWeeds ~= false)
        local canShowMoisture = (self.settings and self.settings.showMoisture ~= false and self.settings.enableMoisture ~= false)

        local curMode = self.displayModes.cell3 or "moisture"
        if curMode == "moisture" then
            self.displayModes.cell3 = canShowWeeds and "weed" or "moisture"
        else
            self.displayModes.cell3 = canShowMoisture and "moisture" or "weed"
        end
        handled = true
    elseif clickedCol == 4 then
        local curMode = self.displayModes.cell4 or "yield"
        if curMode == "yield" then
            self.displayModes.cell4 = "tonPerHour"
        elseif curMode == "tonPerHour" then
            self.displayModes.cell4 = "hectaresPerHour"
        elseif curMode == "hectaresPerHour" then
            self.displayModes.cell4 = "avgHectaresPerHour"
        else
            self.displayModes.cell4 = "yield"
        end
        handled = true
    end

    if handled then
        self.cachedCells = nil
        self.displayTimer = 9999
        self:saveDisplayModes()
        return true
    end
    return false
end

function RHMDraggableHUD:handleCellClickExpanded(cellIndex)
    local handled = false
    if cellIndex == 1 then
        local cur = self.displayModes.cell1 or "load"
        self.displayModes.cell1 = (cur == "load") and "loadHp" or "load"
        handled = true
    elseif cellIndex == 2 then
        local pkgLevel = (self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.packageLevel) or 1
        local mType = self.vehicle and self.vehicle.spec_rhm_Combine and self.vehicle.spec_rhm_Combine.machineType
        local isCropLossEnabled = (self.settings and self.settings.enableCropLoss ~= false)
        local isStrictTierClk = (not self.settings) or (self.settings.tierProgressionMode ~= 2)
        local canShowLoss = ((not isStrictTierClk) or (pkgLevel >= 2)) and (mType ~= "forage" and mType ~= "cotton") and isCropLossEnabled and (self.settings and self.settings.showCropLoss ~= false)

        local curMode = self.displayModes.cell2 or "loss"
        if curMode == "loss" then
            self.displayModes.cell2 = "speed"
        else
            self.displayModes.cell2 = canShowLoss and "loss" or "speed"
        end
        handled = true
    elseif cellIndex == 3 then
        local cur = self.displayModes.cell3 or "moisture"
        self.displayModes.cell3 = (cur == "moisture") and "moistureStatus" or "moisture"
        handled = true
    elseif cellIndex == 4 then
        local cur = self.displayModes.cell4_weed or "weed"
        self.displayModes.cell4_weed = (cur == "weed") and "weedDrag" or "weed"
        handled = true
    elseif cellIndex == 5 then
        local cur = self.displayModes.cell5 or "flowRate"
        self.displayModes.cell5 = (cur == "flowRate") and "tonPerHour" or "flowRate"
        handled = true
    elseif cellIndex == 6 then
        local cur = self.displayModes.cell6 or "yield"
        self.displayModes.cell6 = (cur == "yield") and "avgYield" or "yield"
        handled = true
    elseif cellIndex == 7 then
        local cur = self.displayModes.cell7 or "area"
        if cur == "area" then
            self.displayModes.cell7 = "workRate"
        elseif cur == "workRate" then
            self.displayModes.cell7 = "avgWorkRate"
        else
            self.displayModes.cell7 = "area"
        end
        handled = true
    elseif cellIndex == 8 then
        local cur = self.displayModes.cell8 or "mass"
        if cur == "mass" then
            self.displayModes.cell8 = "volume"
        elseif cur == "volume" then
            self.displayModes.cell8 = "time"
        else
            self.displayModes.cell8 = "mass"
        end
        handled = true
    end

    if handled then
        self.cachedCells = nil
        self.displayTimer = 9999
        self:saveDisplayModes()
        return true
    end
    return false
end

function RHMDraggableHUD:handleClickAt(posX, posY)
    local hudStyle = (self.settings and self.settings.hudStyle) or 2
    local w = self.width
    local h = self.height
    local bodyH = h - self:getHeaderHeight()
    if posY >= (self.y + bodyH) then
        return false
    end
    local cellW = w / 4
    local col = math.floor((posX - self.x) / cellW) + 1
    col = math.max(1, math.min(4, col))

    local handled = false
    if hudStyle == 1 then
        handled = self:handleCellClickCompact(col)
    else
        local isRow1 = (posY >= (self.y + bodyH * 0.5))
        local cellIndex = isRow1 and col or (4 + col)
        handled = self:handleCellClickExpanded(cellIndex)
    end

    return handled
end

function RHMDraggableHUD:handleCellClick(clickedCol)
    local hudStyle = (self.settings and self.settings.hudStyle) or 2
    if hudStyle == 1 then
        return self:handleCellClickCompact(clickedCol)
    else
        return self:handleCellClickExpanded(clickedCol)
    end
end

function RHMDraggableHUD:mouseEvent(posX, posY, isDown, isUp, button)
    if not self:isVisible() then
        self.isDragging = false
        self.hasMoved = false
        self.isNearDock = false
        return false
    end

    -- Yield to active external HUD overlays/dropdowns positioned above our HUD layer when not mid-drag
    if not self.isDragging and RHM_ModCompatibility and RHM_ModCompatibility.isExternalHudBlockingMouse
        and RHM_ModCompatibility.isExternalHudBlockingMouse(posX, posY, self.vehicle) then
        return false
    end

    -- 1. Mouse Button Down (LMB): initiate drag or potential click
    local isLMB = (button == 1) or (Input and button == Input.MOUSE_BUTTON_LEFT)
    if isDown and isLMB then
        if self:isMouseOver(posX, posY) then
            self.isDragging = true
            self.dragStartX = posX
            self.dragStartY = posY
            self.dragInitialHudX = self.x
            self.dragInitialHudY = self.y
            self.hasMoved = false
            self.isNearDock = false
            self.clickPosX = posX
            self.clickPosY = posY
            return true
        end
    end

    -- 2. Ongoing Drag / Mouse Move
    if self.isDragging and not isUp then
        local dx = posX - self.dragStartX
        local dy = posY - self.dragStartY
        if math.abs(dx) > 0.003 or math.abs(dy) > 0.003 then
            self.hasMoved = true
        end

        if self.hasMoved then
            local rawX = self.dragInitialHudX + dx
            local rawY = self.dragInitialHudY + dy
            local screenMargin = 0.003
            rawX = math.max(screenMargin, math.min(1.0 - self.width - screenMargin, rawX))
            rawY = math.max(screenMargin, math.min(1.0 - self.height - screenMargin, rawY))

            local dockX, dockY, dockW = self:getDockedPosition()
            local uiScale = self.uiScale or 1.0
            local snapRadiusX = 0.048 * uiScale
            local snapRadiusY = ((self.settings and self.settings.hudStyle == 2) and 0.070 or 0.048) * uiScale

            if math.abs(rawX - dockX) <= snapRadiusX and math.abs(rawY - dockY) <= snapRadiusY then
                self.isNearDock = true
            else
                self.isNearDock = false
            end

            self.x = rawX
            self.y = rawY
        end
        return true
    end

    -- 3. Mouse Button Up (Release)
    if self.isDragging and isUp then
        self.isDragging = false
        if not self.hasMoved then
            -- Stationary click without drag: cycle cell metric with row & column detection
            self:handleClickAt(self.clickPosX or posX, self.clickPosY or posY)
        else
            -- Drag release: commit new position or snap back to automatic dock
            if self.isNearDock then
                self.isSnapped = true
                local dockX, dockY = self:getDockedPosition()
                self.x = dockX
                self.y = dockY
                if self.settings then
                    self.settings.hudPosX = nil
                    self.settings.hudPosY = nil
                end
            else
                self.isSnapped = false
                if self.settings then
                    self.settings.hudPosX = self.x
                    self.settings.hudPosY = self.y
                end
            end
            if g_realisticHarvestManager and g_realisticHarvestManager.settingsManager and self.settings then
                g_realisticHarvestManager.settingsManager:saveClientSettings(self.settings)
            end
        end
        self.hasMoved = false
        self.isNearDock = false
        return true
    end

    return false
end

function RHMDraggableHUD:delete()
    if self.roundedOverlay then
        self.roundedOverlay:delete()
        self.roundedOverlay = nil
    end
    if self.rectOverlay then
        self.rectOverlay:delete()
        self.rectOverlay = nil
    end

    for _, icon in pairs(self.icons) do
        if icon then icon:delete() end
    end
    self.icons = {}

    rhm_log("RHM [UI]: RHMDraggableHUD unloaded")
end

return RHMDraggableHUD
