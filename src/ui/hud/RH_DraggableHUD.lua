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

local HUD_BG_COLOR = (HUD ~= nil and HUD.COLOR ~= nil and HUD.COLOR.BACKGROUND) or {0.02, 0.02, 0.02, 0.82}
local DOCK_INNER_BG = {0.04, 0.08, 0.02, 0.60}
local SNAP_OUTER_COLOR = {0.0, 0.0, 0.0, 0.88}
local SNAP_GREEN_FALLBACK = {0.61, 0.85, 0.15, 1.0}
local HUD_HEADER_HEIGHT_BASE = 0.0205
local HUD_BODY_HEIGHT_COMPACT = 0.042
local HUD_BODY_HEIGHT_EXPANDED = 0.082
local HUD_BRAND_TITLE = "REALISTIC HARVESTING"
local DEFAULT_HUD_NUM_COL = {0.98, 0.98, 0.98, 0.98}
local DEFAULT_HUD_GRAY_COL = {0.65, 0.68, 0.72, 1.0}
local DEFAULT_HUD_BADGE_COL = {0.68, 0.72, 0.78, 0.90}
local DEFAULT_HUD_SUB_COL = {0.65, 0.68, 0.72, 0.90}
local cachedHudVersionText = nil

local function getHudVersionText()
    if cachedHudVersionText == nil and RHM_Api ~= nil and RHM_Api.VERSION ~= nil then
        cachedHudVersionText = "v" .. tostring(RHM_Api.VERSION)
    end
    return cachedHudVersionText or "v1.6.6.0-beta-4"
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
    RH_UIWidgets.drawPanelBackground(self.roundedOverlay, self.roundedUVs, self.rectOverlay, x, y, w, h, color or HUD_BG_COLOR, 6)
end

function RHMDraggableHUD:drawRect(x, y, w, h, r, g, b, a)
    if not self.rectOverlay then return end
    self.rectOverlay:setPosition(x, y)
    self.rectOverlay:setDimension(w, h)
    self.rectOverlay:setColor(r, g, b, a or 1.0)
    self.rectOverlay:render()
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

local resetHudTextRenderState = RH_UIWidgets.resetTextState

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
    local numCol = cell.color or DEFAULT_HUD_NUM_COL
    local grayCol = (RHM_UIColors and RHM_UIColors.GRAY) or DEFAULT_HUD_GRAY_COL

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
            local bdgCol = cell.headerBadgeColor or DEFAULT_HUD_BADGE_COL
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
                local sc = cell.subColor or DEFAULT_HUD_SUB_COL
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
