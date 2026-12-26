-- EN: Combine Operator Terminal controller (lifecycle, input, dragging, docking, crop/parameter sync).
--     Rendering is delegated to RH_CombineTerminalView / Tabs / SaveModal using RH_UITheme + RH_UIWidgets.
-- UA: Контролер термінала комбайна (життєвий цикл, ввід, перетягування, докінг, зміна культури/параметрів).
--     Рендеринг делегується RH_CombineTerminalView / Tabs / SaveModal через RH_UITheme + RH_UIWidgets.

RH_CombineTerminalController = {}
local CombineTerminalController_mt = Class(RH_CombineTerminalController)

-- Backward-compatible global alias for callers referencing RHMCombineCalibrationGUI
RHMCombineCalibrationGUI = RH_CombineTerminalController

local ART_W = 802
local ART_H = 640

local resolveColorRGBA = RH_UITheme.resolveColorRGBA
local ATLAS_SIZE = RH_UIWidgets.ATLAS_SIZE_1024

-- Live icon definitions used by the 4-tab OEM Terminal (8 dead Classic Tablet icons removed)
local LIVE_ICON_DEFS = {
    load            = {   0, 256,  64,  64 },
    moisture        = { 192, 256,  64,  64 },
    weed            = { 384, 256,  64,  64 },
    mech_concave    = { 578, 256,  62,  64 },
    mech_fan        = { 640, 256,  64,  64 },
    mech_chaffer    = { 704, 256,  64,  64 },
    mech_sieve      = { 768, 256,  64,  64 },
    mech_feedrolls  = { 832, 256,  64,  64 },
    mech_chopper    = { 896, 256,  64,  64 },
    tab_overview    = {   0,   0, 128, 128 },
    tab_calibration = { 256,   0, 128, 128 },
    tab_trip        = { 384,   0, 128, 128 },
    tab_upgrades    = { 640,   0, 128, 128 },
    tab_moisture    = { 896,   0, 128, 128 },
    tab_special     = {   0, 128, 128, 128 },
}

-- Live UI atlas slices used by the 4-tab OEM Terminal (27 dead Classic Tablet slices removed)
local LIVE_UI_SLICES = {
    btn_close              = { 816, 448,  37, 21 },
    btn_close_hover        = { 816, 488,  37, 21 },
    slider_track_std       = {   4, 624, 278, 10 },
    slider_track_std_hover = { 396, 744, 278, 10 },
    slider_thumb           = { 664, 624,  10, 20 },
    slider_thumb_hover     = { 704, 668,  10, 20 },
    btn_step               = { 700, 624,  33, 21 },
    btn_step_hover         = { 588, 668,  33, 21 },
    glyph_minus            = { 744, 624,   9,  3 },
    glyph_plus             = { 760, 624,   9,  9 },
    btn_arrow_left         = { 776, 624,  25, 21 },
    btn_arrow_left_hover   = { 632, 668,  25, 21 },
    btn_arrow_right        = { 808, 624,  25, 21 },
    btn_arrow_right_hover  = { 668, 668,  25, 21 },
    glyph_arrow_left       = { 840, 624,   9,  9 },
    glyph_arrow_right      = { 856, 624,   9,  9 },
    category_notch         = { 872, 624,   8, 16 },
    glyph_close            = { 888, 624,   8,  8 },
    category_line          = {   4, 656, 753,  2 },
    chassis_tl             = { 780, 784,  12, 12 },
    chassis_t              = { 792, 784,  40, 12 },
    chassis_tr             = { 832, 784,  12, 12 },
    chassis_l              = { 780, 796,  12, 40 },
    chassis_c              = { 792, 796,  40, 40 },
    chassis_r              = { 832, 796,  12, 40 },
    chassis_bl             = { 780, 836,  12, 12 },
    chassis_b              = { 792, 836,  40, 12 },
    chassis_br             = { 832, 836,  12, 12 },
}

local function getVehicleRoot(v)
    if not v then return nil end
    return (v.getRootVehicle and v:getRootVehicle()) or v.rootVehicle or v
end

local function resolveControlledVehicle()
    local cv = nil
    if g_realisticHarvestManager and g_realisticHarvestManager.getControlledVehicle then
        cv = g_realisticHarvestManager:getControlledVehicle()
    end
    if not cv then
        if g_localPlayer and g_localPlayer.getCurrentVehicle then
            cv = g_localPlayer:getCurrentVehicle()
        elseif g_currentMission then
            if g_currentMission.getControlledVehicle then
                cv = g_currentMission:getControlledVehicle()
            elseif g_currentMission.controlledVehicle then
                cv = g_currentMission.controlledVehicle
            end
        end
    end
    return cv
end

function RH_CombineTerminalController.new(modDirectory)
    local self = setmetatable({}, CombineTerminalController_mt)
    self.modDirectory = modDirectory
    self.isOpen = false
    self.isCursorActive = false

    -- Fixed 802 x 640 OEM Terminal dimensions
    self.ui = {
        x = 0.56,
        y = 0.35,
        w = 0.424,
        h = ART_H / 1080.0,
    }

    self.activeVehicle = nil
    self.controllerVehicle = nil
    self.mouseX = 0
    self.mouseY = 0
    self.hoveredParameter = nil
    self.draggingSlider = nil
    self.draggingSliderRatio = nil
    self.profileScrollbar = nil
    self.isDraggingProfileScroll = false
    self.profileScrollGrabOffsetY = 0

    self.savedCameraRotatableInfo = {}
    self.savedCameraZoomInfo = {}

    self.lastScrollTimeStamp = 0
    self.scrollDelayMs = 100

    self.buttons = {}
    self.sliders = {}
    self._cachedHarvestContext = {}

    -- Dragging & Magnetic Snapping System
    self.isDraggingTablet = false
    self.dragOffsetTabletX = 0
    self.dragOffsetTabletY = 0
    self.hasCustomPosition = false
    self.isNearDock = false

    -- Pixel overlay & atlas overlays
    self.overlay = Overlay.new("dataS/menu/base/graph_pixel.png", 0, 0, 1, 1)
    self.overlay:setUVs(RH_UITheme.UNIT_UVS)

    local atlasPath = Utils.getFilename("textures/rhm_atlas.png", self.modDirectory)
    self.roundedOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
    self.roundedUVs = RH_UIWidgets.createRoundedPanelUVs()

    self.iconOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
    self.iconUVs = {}
    for name, coords in pairs(LIVE_ICON_DEFS) do
        self.iconUVs[name] = GuiUtils.getUVs(coords, ATLAS_SIZE)
    end

    self.atlasOverlay = Overlay.new(atlasPath, 0, 0, 1, 1)
    self.uiUVs = {}
    for name, coords in pairs(LIVE_UI_SLICES) do
        self.uiUVs[name] = GuiUtils.getUVs(coords, ATLAS_SIZE)
    end

    self.oemTab = 1
    self.oemProfileFilter = 1
    self._oemForecastCache = nil
    self._oemForecastTime = 0
    self._oemForecastKey = ""

    return self
end

function RH_CombineTerminalController:delete()
    if self.overlay then
        self.overlay:delete()
        self.overlay = nil
    end
    if self.roundedOverlay then
        self.roundedOverlay:delete()
        self.roundedOverlay = nil
    end
    if self.iconOverlay then
        self.iconOverlay:delete()
        self.iconOverlay = nil
    end
    if self.atlasOverlay then
        self.atlasOverlay:delete()
        self.atlasOverlay = nil
    end
    self.roundedUVs = nil
    self.iconUVs = nil
    self.uiUVs = nil
end

-- ---------------------------------------------------------------------------
-- Delegated Rendering Helpers (backed by RH_UIWidgets)
-- ---------------------------------------------------------------------------

function RH_CombineTerminalController:_resetTextState()
    RH_UIWidgets.resetTextState()
end

function RH_CombineTerminalController:checkHover(x, y, w, h)
    return RH_UIWidgets.checkHover(self.mouseX, self.mouseY, x, y, w, h)
end

function RH_CombineTerminalController:drawRect(x, y, w, h, color)
    RH_UIWidgets.drawRect(self.overlay, x, y, w, h, color)
end

function RH_CombineTerminalController:drawBorder(x, y, w, h, color, thicknessPx)
    RH_UIWidgets.drawBorder(self.overlay, x, y, w, h, color, thicknessPx)
end

function RH_CombineTerminalController:drawPanelBackground(x, y, w, h, color, cornerSizePx)
    RH_UIWidgets.drawPanelBackground(self.roundedOverlay, self.roundedUVs, self.overlay, x, y, w, h, color, cornerSizePx)
end

function RH_CombineTerminalController:drawRoundedBox(x, y, w, h, fillCol, borderCol, cornerPx, borderThicknessPx)
    RH_UIWidgets.drawRoundedBox(self.roundedOverlay, self.roundedUVs, self.overlay, x, y, w, h, fillCol, borderCol, cornerPx, borderThicknessPx)
end

function RH_CombineTerminalController:drawChassis9Slice(x, y, w, h, cW, cH)
    return RH_UIWidgets.drawChassis9Slice(self.atlasOverlay, self.uiUVs, x, y, w, h, cW, cH, 1.0)
end

function RH_CombineTerminalController:drawUITexture(keyOrOverlay, x, y, w, h, color)
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local px = math.floor(x * screenW + 0.5) / screenW
    local py = math.floor(y * screenH + 0.5) / screenH
    local pw = math.max(1 / screenW, math.floor(w * screenW + 0.5) / screenW)
    local ph = math.max(1 / screenH, math.floor(h * screenH + 0.5) / screenH)

    if type(keyOrOverlay) == "table" and keyOrOverlay.render then
        keyOrOverlay:setPosition(px, py)
        keyOrOverlay:setDimension(pw, ph)
        if color then
            local r, g, b, a = resolveColorRGBA(color, 1.0)
            keyOrOverlay:setColor(r, g, b, a)
        else
            keyOrOverlay:setColor(1, 1, 1, 1)
        end
        keyOrOverlay:render()
        return
    end

    local uvs = (type(keyOrOverlay) == "string") and self.uiUVs and self.uiUVs[keyOrOverlay] or nil
    if uvs and self.atlasOverlay then
        if color then
            local r, g, b, a = resolveColorRGBA(color, 1.0)
            RH_UIWidgets.renderSlice(self.atlasOverlay, px, py, pw, ph, uvs, r, g, b, a)
        else
            RH_UIWidgets.renderSlice(self.atlasOverlay, px, py, pw, ph, uvs, 1, 1, 1, 1)
        end
    end
end

function RH_CombineTerminalController:drawAtlasIcon(name, x, y, size, color)
    local uvs = self.iconUVs and self.iconUVs[name]
    if not uvs or not self.iconOverlay then return end
    local aspect = (g_screenWidth or 1920) / (g_screenHeight or 1080)
    local w = size / aspect
    local r, g, b, a = resolveColorRGBA(color, 1.0)
    RH_UIWidgets.renderSlice(self.iconOverlay, x, y, w, size, uvs, r, g, b, a)
end

-- ---------------------------------------------------------------------------
-- Docking, Open / Close & Crop Selection
-- ---------------------------------------------------------------------------

function RH_CombineTerminalController:getDockedPosition()
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local rawX = 1.0 - self.ui.w - 0.016
    local rawY = math.max(0.04, 0.880 - self.ui.h)
    local dockX = math.floor(rawX * screenW + 0.5) / screenW
    local dockY = math.floor(rawY * screenH + 0.5) / screenH
    return dockX, dockY, self.ui.w, self.ui.h
end

function RH_CombineTerminalController:toggle(vehicle)
    if self.isOpen then
        local currentRoot = getVehicleRoot(self.activeVehicle)
        local newRoot = getVehicleRoot(vehicle)
        self:close()
        if currentRoot ~= nil and newRoot ~= nil and currentRoot ~= newRoot then
            self:open(vehicle)
        end
    else
        self:open(vehicle)
    end
end

function RH_CombineTerminalController:open(vehicle)
    if self.isOpen then return end

    local cv = resolveControlledVehicle()
    local callerVehicle = vehicle or cv
    if cv then
        local cvRoot = getVehicleRoot(cv)
        local callerRoot = getVehicleRoot(callerVehicle)
        if not callerRoot or callerRoot ~= cvRoot then
            callerVehicle = cv
        end
    end

    local combineVehicle = callerVehicle
    if combineVehicle and not (combineVehicle.spec_rhm_Combine and combineVehicle.spec_rhm_Combine.isRhmCombine == true) then
        local found = RHM_Api and RHM_Api.findCombine and RHM_Api.findCombine(combineVehicle)
        if found and found.spec_rhm_Combine and found.spec_rhm_Combine.isRhmCombine == true then
            combineVehicle = found
        else
            rhm_log("RHM [UI]: [GUI] No combine with spec_rhm_Combine found in vehicle hierarchy")
            return
        end
    end

    if not combineVehicle or not (combineVehicle.spec_rhm_Combine and combineVehicle.spec_rhm_Combine.isRhmCombine == true) then
        return
    end

    self.isOpen = true

    local cSpec = combineVehicle.spec_rhm_Combine
    if cSpec and (cSpec.packageLevel or 1) >= 3 then
        local nm = g_realisticHarvestManager and g_realisticHarvestManager.notificationManager
        if nm ~= nil and nm.triggerEventTutorial ~= nil then
            nm:triggerEventTutorial(
                "ASYM_STRATEGIES",
                "rhm_tut_strategies_title", "COUPLED CALIBRATION & STRATEGIES",
                "rhm_tut_strategies_msg",
                "Rotor/concave and fan/sieve sliders interact: tighter threshing cuts loss but increases cracked grain; "
                .. "stronger airflow cleans trash but risks blow-over. Tier 3 shows +/- Advisor hints; "
                .. "Tier 4 adds Balanced, Quality, and Max Throughput strategies with Auto-Trim.",
                0
            )
        end
    end

    local aspect = (g_screenWidth or 1920) / (g_screenHeight or 1080)
    self.ui.h = ART_H / 1080.0
    self.ui.w = (ART_W / 1080.0) / aspect
    if not self.hasCustomPosition then
        local dockX, dockY = self:getDockedPosition()
        self.ui.x = dockX
        self.ui.y = dockY
    end

    if RHM_ModCompatibility and RHM_ModCompatibility.onCalibrationGUIOpened then
        RHM_ModCompatibility.onCalibrationGUIOpened()
    end

    g_inputBinding:setShowMouseCursor(true)
    self.isCursorActive = true

    local camTarget = (cv and cv.spec_enterable and cv)
                   or (callerVehicle and callerVehicle.spec_enterable and callerVehicle)
                   or (combineVehicle and combineVehicle.spec_enterable and combineVehicle)

    if camTarget and camTarget.spec_enterable then
        RHMInputUtil.setCameraRotation(camTarget, false, self.savedCameraRotatableInfo)
        RHMInputUtil.setCameraZoom(camTarget, false, self.savedCameraZoomInfo)
    end

    self.activeVehicle = combineVehicle
    self.controllerVehicle = cv or callerVehicle or combineVehicle

    -- Validate active crop on the combine
    if combineVehicle.spec_rhm_Combine and combineVehicle.spec_rhm_Combine.combineMemory then
        local mem = combineVehicle.spec_rhm_Combine.combineMemory
        local mType = combineVehicle.spec_rhm_Combine.machineType or "grain"
        local mapCrops = RHM_CombineSettingsDatabase:getCropNamesForMachineType(mType, combineVehicle)

        local isValidCrop = false
        local canonicalCurrent = RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName
            and RHM_CombineSettingsDatabase:getCanonicalCropName(mem.currentCrop)
        if mem.currentCrop and mapCrops then
            for _, c in ipairs(mapCrops) do
                if c == mem.currentCrop or (canonicalCurrent and c == canonicalCurrent) then
                    if mem.currentCrop ~= c then
                        mem:switchCrop(c)
                    end
                    isValidCrop = true
                    break
                end
            end
            if not isValidCrop and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.cropAliases then
                local alias = RHM_CombineSettingsDatabase.cropAliases[mem.currentCrop]
                if alias then
                    local canonicalAlias = RHM_CombineSettingsDatabase:getCanonicalCropName(alias)
                    for _, c in ipairs(mapCrops) do
                        if c == alias or (canonicalAlias and c == canonicalAlias) then
                            mem:switchCrop(c)
                            isValidCrop = true
                            break
                        end
                    end
                end
            end
        end

        if not isValidCrop and mapCrops and #mapCrops > 0 then
            local defaultCrop = mapCrops[1]
            local preferred = (mType == "grain" and "WHEAT")
                           or (mType == "root" and "POTATO")
                           or (mType == "forage" and "MAIZE_FORAGE")
                           or (mType == "cotton" and "COTTON")
                           or (mType == "grape" and "GRAPE")
                           or (mType == "olive" and "OLIVE")
            if preferred then
                for _, c in ipairs(mapCrops) do
                    if c == preferred then
                        defaultCrop = preferred
                        break
                    end
                end
            end
            if mem.currentCrop ~= defaultCrop then
                mem:switchCrop(defaultCrop)
            end
            if combineVehicle.spec_rhm_Combine.loadCalculator then
                combineVehicle.spec_rhm_Combine.loadCalculator.currentCrop = defaultCrop
            end
        end
    end
end

function RH_CombineTerminalController:close()
    if not self.isOpen then return end
    if self.isSaveModalOpen and self.closeSaveProfileModal then
        self:closeSaveProfileModal()
    end
    self.isOpen = false
    self.isCursorActive = false
    self.draggingSlider = nil
    self.draggingSliderRatio = nil
    self.profileScrollbar = nil
    self.isDraggingProfileScroll = false
    self.profileScrollGrabOffsetY = 0
    self.isDraggingTablet = false
    self.isNearDock = false

    local vehicle = self.controllerVehicle
        or (g_realisticHarvestManager and g_realisticHarvestManager:getControlledVehicle())
        or self.activeVehicle
    local restoreTarget = (vehicle and vehicle.spec_enterable and vehicle)
                       or (self.activeVehicle and self.activeVehicle.spec_enterable and self.activeVehicle)

    local otherSystemOwnsCursor = false
    if CpHud and CpHud.isHudActive then
        otherSystemOwnsCursor = true
    end
    if AutoDrive and AutoDrive.isEditorModeEnabled and AutoDrive:isEditorModeEnabled() then
        otherSystemOwnsCursor = true
    end
    if VehicleMouseCursor and VehicleMouseCursor._cursorOwned then
        otherSystemOwnsCursor = true
    end

    if not otherSystemOwnsCursor then
        g_inputBinding:setShowMouseCursor(false)
    end

    if restoreTarget and restoreTarget.spec_enterable then
        RHMInputUtil.setCameraRotation(restoreTarget, true, self.savedCameraRotatableInfo)
        RHMInputUtil.setCameraZoom(restoreTarget, true, self.savedCameraZoomInfo)
    end

    self.savedCameraRotatableInfo = {}
    self.savedCameraZoomInfo = {}
    self.activeVehicle = nil
    self.controllerVehicle = nil
    self.hoveredParameter = nil
end

function RH_CombineTerminalController:cycleCrop(direction)
    local spec = self.activeVehicle and self.activeVehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory then return end

    local machineType = spec.machineType or "grain"
    local crops = RHM_CombineSettingsDatabase:getCropNamesForMachineType(machineType, self.activeVehicle)
    if not crops or #crops == 0 then return end

    local current = spec.combineMemory.currentCrop
    local canonicalCurrent = RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCanonicalCropName
        and RHM_CombineSettingsDatabase:getCanonicalCropName(current)
    local index = 1

    if current then
        for i, name in ipairs(crops) do
            if name == current or (canonicalCurrent and name == canonicalCurrent) then
                index = i
                break
            end
        end
        if index == 1 and crops[1] ~= current and (not canonicalCurrent or crops[1] ~= canonicalCurrent)
            and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.cropAliases then
            local alias = RHM_CombineSettingsDatabase.cropAliases[current]
            if alias then
                local canonicalAlias = RHM_CombineSettingsDatabase:getCanonicalCropName(alias)
                for i, name in ipairs(crops) do
                    if name == alias or (canonicalAlias and name == canonicalAlias) then
                        index = i
                        break
                    end
                end
            end
        end
        index = index + direction
    else
        index = (direction > 0) and 1 or #crops
    end

    if index > #crops then index = 1 end
    if index < 1 then index = #crops end

    spec.combineMemory:switchCrop(crops[index])
end

-- ---------------------------------------------------------------------------
-- Update & Draw Loop
-- ---------------------------------------------------------------------------

function RH_CombineTerminalController:update(dt)
    if not self.isOpen then return end

    if g_inputBinding and g_inputBinding.setShowMouseCursor then
        g_inputBinding:setShowMouseCursor(true)
    end

    -- Keep camera rotation and translation blocked while terminal is open
    local vehicle = self.controllerVehicle
        or (g_realisticHarvestManager and g_realisticHarvestManager:getControlledVehicle())
        or self.activeVehicle
    local camTarget = (vehicle and vehicle.spec_enterable and vehicle)
                   or (self.activeVehicle and self.activeVehicle.spec_enterable and self.activeVehicle)
    if camTarget and camTarget.spec_enterable and camTarget.spec_enterable.cameras then
        for _, camera in pairs(camTarget.spec_enterable.cameras) do
            camera.isRotatable = false
            camera.allowTranslation = false
        end
    end

    -- Suppress external interactive control focus while terminal is open
    if g_currentMission and g_currentMission.interactiveControl then
        if g_currentMission.interactiveControl.activeController ~= nil then
            if type(g_currentMission.interactiveControl.setActiveInteractiveController) == "function" then
                g_currentMission.interactiveControl:setActiveInteractiveController(nil)
            end
        end
    end

    -- Suppress external cursor overlay while terminal is open
    if VehicleMouseCursor ~= nil and VehicleMouseCursor._cursorGui ~= nil then
        if VehicleMouseCursor._cursorGui.isOpen then
            VehicleMouseCursor._cursorGui.isOpen = false
        end
        VehicleMouseCursor._cursorOwned = false
    end

    if not self.activeVehicle or self.activeVehicle.isDeleted then
        self:close()
        return
    end

    local cv = resolveControlledVehicle()
    local isEntered = false
    if cv and self.activeVehicle then
        if getVehicleRoot(cv) == getVehicleRoot(self.activeVehicle) then
            isEntered = true
        else
            local combineInCv = RHM_Api and RHM_Api.findCombine and RHM_Api.findCombine(cv)
            if combineInCv and combineInCv == self.activeVehicle then
                isEntered = true
            end
        end
    end

    if not isEntered then
        self:close()
        return
    end

    if self.draggingSlider and Input and Input.isMouseButtonPressed and not Input.isMouseButtonPressed(Input.MOUSE_BUTTON_LEFT) then
        self.draggingSlider = nil
        self.draggingSliderRatio = nil
    end

    if self.isDraggingProfileScroll and Input and Input.isMouseButtonPressed and not Input.isMouseButtonPressed(Input.MOUSE_BUTTON_LEFT) then
        self.isDraggingProfileScroll = false
        self.profileScrollGrabOffsetY = 0
    end

    if self.isDraggingTablet and Input and Input.isMouseButtonPressed and not Input.isMouseButtonPressed(Input.MOUSE_BUTTON_LEFT) then
        self.isDraggingTablet = false
        if self.hasMovedTablet then
            if self.isNearDock then
                local dockX, dockY = self:getDockedPosition()
                self.ui.x = dockX
                self.ui.y = dockY
                self.hasCustomPosition = false
            else
                self.hasCustomPosition = true
            end
        end
        self.isNearDock = false
    end
end

function RH_CombineTerminalController:draw()
    if not self.isOpen then return end
    if not (g_currentMission and g_currentMission.hud) then return end

    RH_UIWidgets.resetTextState()

    -- Clear reusable hit-test lists without reallocating tables each frame
    local btns = self.buttons
    for i = #btns, 1, -1 do btns[i] = nil end
    local slds = self.sliders
    for i = #slds, 1, -1 do slds[i] = nil end
    self.hoveredParameter = nil
    self.profileScrollbar = nil

    local ui = self.ui
    local spec = self.activeVehicle and self.activeVehicle.spec_rhm_Combine
    local memory = spec and spec.combineMemory
    if not memory and self.activeVehicle and rhm_Combine and rhm_Combine.getOrInitCombineMemory then
        memory = rhm_Combine.getOrInitCombineMemory(self.activeVehicle)
    end

    local machineType = spec and (spec.machineType or (memory and memory.machineType)) or "grain"
    local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(machineType)
    local packageLevel = (spec and spec.packageLevel) or 1
    local harvestContext = self:getHarvestContext(machineType)

    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local aspect = screenW / screenH
    local activeArtH = (RH_CombineTerminalView and RH_CombineTerminalView.ART_H) or ART_H

    ui.h = activeArtH / 1080.0
    ui.w = (ART_W / 1080.0) / aspect

    local dockX, dockY, dockW, _ = self:getDockedPosition()
    if not self.hasCustomPosition and not self.isDraggingTablet then
        ui.x = dockX
        ui.y = dockY
    end

    if self.isDraggingTablet and self.isNearDock then
        RH_UIWidgets.drawDockSnapPlaceholder(self, dockX, dockY, dockW, ui.h)
    end

    if RH_CombineTerminalView ~= nil and RH_CombineTerminalView.draw ~= nil then
        RH_CombineTerminalView.draw(self, spec, memory, activeParams, machineType, packageLevel, harvestContext)
    end

    -- Scroll wheel handling
    if self.lastScrollTimeStamp + self.scrollDelayMs < g_time then
        local mx, my = self.mouseX, self.mouseY
        if (not mx or not my or (mx == 0 and my == 0)) and g_lastMousePosX and g_lastMousePosY then
            mx, my = g_lastMousePosX, g_lastMousePosY
        end
        if mx and my and mx >= ui.x and mx <= ui.x + ui.w and my >= ui.y and my <= ui.y + ui.h then
            if Input.isMouseButtonPressed(Input.MOUSE_BUTTON_WHEEL_UP) then
                self.lastScrollTimeStamp = g_time
                self:handleWheelScroll(1, mx, my)
            elseif Input.isMouseButtonPressed(Input.MOUSE_BUTTON_WHEEL_DOWN) then
                self.lastScrollTimeStamp = g_time
                self:handleWheelScroll(-1, mx, my)
            end
        end
    end

    -- OEM-styled Save Profile Modal overlay
    if self.isSaveModalOpen and self.drawSaveProfileModal then
        self:drawSaveProfileModal(spec, memory, ui.h / activeArtH)
    end

    RH_UIWidgets.resetTextState()
end

-- ---------------------------------------------------------------------------
-- Cutter Working Width & Harvest Context
-- ---------------------------------------------------------------------------

local _widthCandidates = {}
local _widthVisited = {}
local function collectWidthImplements(veh)
    if not veh or _widthVisited[veh] then return end
    _widthVisited[veh] = true
    table.insert(_widthCandidates, veh)
    if veh.getAttachedImplements then
        for _, impl in pairs(veh:getAttachedImplements()) do
            if impl.object then
                collectWidthImplements(impl.object)
            end
        end
    end
end

function RH_CombineTerminalController:getCutterWorkingWidth(v)
    if not v then return 0 end
    local w = 0

    if RHM_Api and RHM_Api.getWorkingWidth then
        local rawW = RHM_Api.getWorkingWidth(v)
        if rawW and tonumber(rawW) and tonumber(rawW) > 0 then
            w = math.max(w, tonumber(rawW))
        end
    end

    local spec = v.spec_rhm_Combine
    if w == 0 and spec and spec.loadCalculator and spec.loadCalculator.lastHeaderWidth and spec.loadCalculator.lastHeaderWidth > 0 then
        w = math.max(w, spec.loadCalculator.lastHeaderWidth)
    end

    for i = #_widthCandidates, 1, -1 do _widthCandidates[i] = nil end
    for k in pairs(_widthVisited) do _widthVisited[k] = nil end
    local candidates = _widthCandidates

    if rhm_Combine and rhm_Combine.getAllAttachedCutters then
        local cutters = rhm_Combine.getAllAttachedCutters(v)
        for c, _ in pairs(cutters) do
            collectWidthImplements(c)
        end
    end
    collectWidthImplements(v)

    for _, obj in ipairs(candidates) do
        if obj.getWorkingWidth then
            local raw = obj:getWorkingWidth()
            if raw and tonumber(raw) and tonumber(raw) > 0 then w = math.max(w, tonumber(raw)) end
        end
        if obj.spec_cutter and obj.spec_cutter.workingWidth and obj.spec_cutter.workingWidth > 0 then
            w = math.max(w, obj.spec_cutter.workingWidth)
        end
        if obj.spec_cutter and obj.spec_cutter.cutterWorkWidth and obj.spec_cutter.cutterWorkWidth > 0 then
            w = math.max(w, obj.spec_cutter.cutterWorkWidth)
        end
        if obj.getAIMarkers then
            local mLeft, mRight = obj:getAIMarkers()
            if mLeft and mRight and MathUtil and getWorldTranslation then
                local x1, _, z1 = getWorldTranslation(mLeft)
                local x2, _, z2 = getWorldTranslation(mRight)
                local markerDist = MathUtil.vector2Length(x2 - x1, z2 - z1)
                if markerDist and markerDist > 0 then
                    w = math.max(w, markerDist)
                end
            end
        end
        if obj.spec_workArea and obj.spec_workArea.workAreas and MathUtil and getWorldTranslation then
            for _, wa in pairs(obj.spec_workArea.workAreas) do
                if wa.start and wa.width then
                    local sx, _, sz = getWorldTranslation(wa.start)
                    local wx, _, wz = getWorldTranslation(wa.width)
                    local areaWidth = MathUtil.vector2Length(wx - sx, wz - sz)
                    if areaWidth and areaWidth > 0 then w = math.max(w, areaWidth) end
                end
            end
        end
        if obj.configFileName and g_storeManager and g_storeManager.getItemByXMLFilename then
            local item = g_storeManager:getItemByXMLFilename(obj.configFileName)
            if item and item.specs and item.specs.workingWidth then
                local num = tonumber(string.match(tostring(item.specs.workingWidth), "%d+%.?%d*"))
                if num and num > 0 then w = math.max(w, num) end
            end
        end
        if obj.xmlFile and obj.xmlFile.getValue then
            local rawXML = obj.xmlFile:getValue("vehicle.storeData.specs.workingWidth")
            if rawXML then
                local num = tonumber(string.match(tostring(rawXML), "%d+%.?%d*"))
                if num and num > 0 then w = math.max(w, num) end
            end
        end
    end

    return w
end

function RH_CombineTerminalController:getHarvestContext(machineType)
    local dayTimeHours, isRaining = 12.0, false
    if RHM_MoistureAdapter and RHM_MoistureAdapter.getEnvironmentContext then
        dayTimeHours, isRaining = RHM_MoistureAdapter.getEnvironmentContext()
    end

    self._cachedHarvestContext = self._cachedHarvestContext or {}
    local ctx = self._cachedHarvestContext
    local isMoistureEnabled = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false)
    if self.activeVehicle and self.activeVehicle.spec_rhm_Combine then
        local rhmSpec = self.activeVehicle.spec_rhm_Combine
        local m = isMoistureEnabled and ((rhmSpec.data and rhmSpec.data.moisture) or 0) or 0
        local mLimit = rhmSpec.data and rhmSpec.data.moistureLimit
        local mMode = isMoistureEnabled and (rhmSpec.data and rhmSpec.data.moistureMode) or nil
        local hasMeasured = isMoistureEnabled and m > 0.1
        local strawRatio = hasMeasured and (rhmSpec.data and rhmSpec.data.strawWetnessRatio) or nil
        local soilPct = hasMeasured and (rhmSpec.data and rhmSpec.data.soilMoisturePct) or 0
        if not hasMeasured then
            m = 0
        end

        ctx.machineType = machineType or rhmSpec.machineType or "grain"
        ctx.moisture = m
        ctx.moistureLimit = mLimit
        ctx.moistureMinDry = hasMeasured and (rhmSpec.data and rhmSpec.data.moistureMinDry) or nil
        ctx.dryLossRate = hasMeasured and (rhmSpec.data and rhmSpec.data.dryLossRate) or nil
        ctx.soilFrost = isMoistureEnabled and (rhmSpec.data and rhmSpec.data.soilFrost) or nil
        ctx.soilTypeIdx = (rhmSpec.data and rhmSpec.data.soilTypeIdx) or nil
        ctx.moistureMode = mMode
        ctx.strawWetnessRatio = strawRatio
        ctx.soilMoisturePct = soilPct
        ctx.weedRatio = (rhmSpec.data and rhmSpec.data.weedRatio)
            or (rhmSpec.loadCalculator and rhmSpec.loadCalculator.currentWeedRatio) or 0
        local liveYield = (rhmSpec.data and rhmSpec.data.yield) or 0
        if liveYield > 0.1 then
            rhmSpec._rhmLastValidYield = liveYield
            ctx.yield = liveYield
        else
            ctx.yield = (rhmSpec._rhmLastValidYield and rhmSpec._rhmLastValidYield > 0.1 and rhmSpec._rhmLastValidYield)
                or (rhmSpec.loadCalculator and rhmSpec.loadCalculator.lastValidYield and rhmSpec.loadCalculator.lastValidYield > 0.1
                    and rhmSpec.loadCalculator.lastValidYield)
                or 0
        end
        ctx.isPickup = (rhmSpec.data and rhmSpec.data.isPickup) or false
        ctx.fillType = rhmSpec.lastFillType or (rhmSpec.trip and rhmSpec.trip.fillTypeIndex)
        ctx.fruitType = rhmSpec.lastFruitType
        ctx.dayTime = dayTimeHours
        ctx.isRaining = isRaining
        return ctx
    end
    ctx.machineType = machineType or "grain"
    ctx.moisture = 0
    ctx.moistureLimit = nil
    ctx.moistureMinDry = nil
    ctx.dryLossRate = nil
    ctx.soilFrost = nil
    ctx.soilTypeIdx = nil
    ctx.moistureMode = nil
    ctx.strawWetnessRatio = nil
    ctx.soilMoisturePct = nil
    ctx.weedRatio = 0
    ctx.yield = 0
    ctx.isPickup = false
    ctx.fillType = nil
    ctx.fruitType = nil
    ctx.dayTime = dayTimeHours
    ctx.isRaining = isRaining
    return ctx
end

-- ---------------------------------------------------------------------------
-- Sliders, Scrollbar & Mouse Input
-- ---------------------------------------------------------------------------

function RH_CombineTerminalController:stepParameter(param, direction, isFast)
    local spec = self.activeVehicle and self.activeVehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory or not param then return end

    local memory = spec.combineMemory
    local val = memory.currentSettings[param] or 0
    local machineType = spec.machineType or "grain"

    if param == "targetEngineLoad" then
        local step = isFast and 10 or 5
        local snapped = math.floor((val / step) + 0.5) * step
        local newLoad
        if math.abs(val - snapped) > 0.01 then
            newLoad = (direction > 0) and (math.ceil(val / step) * step) or (math.floor(val / step) * step)
        else
            newLoad = snapped + (direction * step)
        end
        memory:updateSetting(param, math.max(70, math.min(100, newLoad)))
        return
    end

    if RHM_UnitConverter and RHM_UnitConverter.percentToPhysical and RHM_UnitConverter.getPhysicalRange then
        local physVal = RHM_UnitConverter.percentToPhysical(param, val, machineType)
        local range = RHM_UnitConverter.getPhysicalRange(param, machineType)
        if range then
            local stepValue = (range.step or ((range.unit == "RPM") and 10 or 1.0)) * (isFast and 5 or 1)
            local targetPhysVal
            local snapped = math.floor((physVal / stepValue) + 0.5) * stepValue
            if math.abs(physVal - snapped) > 0.01 then
                targetPhysVal = (direction > 0) and (math.ceil(physVal / stepValue) * stepValue)
                    or (math.floor(physVal / stepValue) * stepValue)
            else
                targetPhysVal = snapped + (stepValue * direction)
            end
            local targetPercent = RHM_UnitConverter.physicalToPercent(param, targetPhysVal, machineType)
            if math.abs(targetPercent - val) < 0.5 then
                targetPercent = val + (direction * (isFast and 5 or 1))
            end
            memory:updateSetting(param, math.max(0, math.min(100, math.floor(targetPercent + 0.5))))
            return
        end
    end

    memory:updateSetting(param, math.max(0, math.min(100, val + (direction * (isFast and 5 or 1)))))
end

function RH_CombineTerminalController:updateSliderFromMouse(slider, posX)
    if not slider or not posX then return end
    local param = slider.param
    local spec = self.activeVehicle and self.activeVehicle.spec_rhm_Combine
    if not spec or not spec.combineMemory then return end

    local trackX = slider.trackX or slider.x
    local trackW = slider.trackW or slider.w
    if not trackX or not trackW or trackW <= 0 then return end

    local ratio = math.max(0.0, math.min(1.0, (posX - trackX) / trackW))
    self.draggingSliderRatio = ratio

    if param == "targetEngineLoad" then
        local percent = math.max(70, math.min(100, math.floor(70 + (ratio * 30.0) + 0.5)))
        if spec.combineMemory.currentSettings[param] ~= percent then
            spec.combineMemory:updateSetting(param, percent)
        end
        return
    end

    local percent = math.max(0, math.min(100, math.floor(ratio * 100.0 + 0.5)))
    if spec.combineMemory.currentSettings[param] ~= percent then
        spec.combineMemory:updateSetting(param, percent)
    end
end

function RH_CombineTerminalController:scrollProfilesList(deltaRows)
    local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
    local mem = self.activeVehicle and self.activeVehicle.spec_rhm_Combine and self.activeVehicle.spec_rhm_Combine.combineMemory
    local mTypeScroll = (mem and mem.machineType) or "grain"
    local filterMode = self.oemProfileFilter or 1
    local curCrop = mem and mem.currentCrop
    local cropFilter = (filterMode == 2 and curCrop) and curCrop or nil
    local list = (pm and pm.getDisplayProfiles and pm:getDisplayProfiles(cropFilter, mTypeScroll, self.activeVehicle))
        or (pm and pm.getNamedProfiles and pm:getNamedProfiles(cropFilter))
    local totalRows = math.ceil((list and #list or 0) / 2)
    local maxOffset = math.max(0, totalRows - 4)
    local cur = self.profileScrollOffset or 0
    self.profileScrollOffset = math.max(0, math.min(maxOffset, cur + (deltaRows or 0)))
end

function RH_CombineTerminalController:updateProfileScrollFromMouse(posY)
    local sb = self.profileScrollbar
    if not sb or not posY or (sb.maxOffset or 0) <= 0 then return end
    local usableBottom = sb.y + (sb.thumbH * 0.5)
    local usableTop = (sb.y + sb.h) - (sb.thumbH * 0.5)
    local span = usableTop - usableBottom
    local ratioFromTop = (span <= 0.0001) and 0.0 or math.max(0.0, math.min(1.0, (usableTop - posY) / span))
    self.profileScrollOffset = math.max(0, math.min(sb.maxOffset, math.floor(ratioFromTop * sb.maxOffset + 0.5)))
end

function RH_CombineTerminalController:mouseEvent(posX, posY, isDown, isUp, button)
    if not self.isOpen then return end

    self.mouseX = posX
    self.mouseY = posY

    local isLMB = (button == 1) or (Input and button == Input.MOUSE_BUTTON_LEFT)
    local insideGUI = posX >= self.ui.x and posX <= self.ui.x + self.ui.w
        and posY >= self.ui.y and posY <= self.ui.y + self.ui.h

    if self.isDraggingProfileScroll then
        if isUp then
            self.isDraggingProfileScroll = false
            self.profileScrollGrabOffsetY = 0
            return true
        end
        self:updateProfileScrollFromMouse(posY - (self.profileScrollGrabOffsetY or 0))
        return true
    end

    if self.draggingSlider then
        if isUp then
            self.draggingSlider = nil
            self.draggingSliderRatio = nil
            return true
        end
        self:updateSliderFromMouse(self.draggingSlider, posX)
        return true
    end

    if self.isDraggingTablet and not isUp then
        local dx = posX - (self.dragStartX or posX)
        local dy = posY - (self.dragStartY or posY)
        if math.abs(dx) > 0.002 or math.abs(dy) > 0.002 then
            self.hasMovedTablet = true
        end
        if self.hasMovedTablet then
            local rawX = (self.dragInitialTabletX or self.ui.x) + dx
            local rawY = (self.dragInitialTabletY or self.ui.y) + dy
            local screenMargin = 0.003
            rawX = math.max(screenMargin, math.min(1.0 - self.ui.w - screenMargin, rawX))
            rawY = math.max(screenMargin, math.min(1.0 - self.ui.h - screenMargin, rawY))
            local dockX, dockY = self:getDockedPosition()
            self.isNearDock = (math.abs(rawX - dockX) <= 0.045 and math.abs(rawY - dockY) <= 0.045)
            self.ui.x = rawX
            self.ui.y = rawY
            self.hasCustomPosition = true
        end
        return true
    end

    if self.isDraggingTablet and isUp then
        self.isDraggingTablet = false
        if self.hasMovedTablet then
            if self.isNearDock then
                local dockX, dockY = self:getDockedPosition()
                self.ui.x = dockX
                self.ui.y = dockY
                self.hasCustomPosition = false
            else
                self.hasCustomPosition = true
            end
        end
        self.isNearDock = false
        return true
    end

    local isWheel = button == Input.MOUSE_BUTTON_WHEEL_UP or button == Input.MOUSE_BUTTON_WHEEL_DOWN
    if isWheel and insideGUI then
        if isDown then
            local wheelUp = button == Input.MOUSE_BUTTON_WHEEL_UP
            local delta = wheelUp and 1 or -1
            local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
            self.lastScrollTimeStamp = g_time
            if self.oemTab == 4 and not self.isSaveModalOpen then
                local step = isFast and 3 or 1
                self:scrollProfilesList(wheelUp and -step or step)
            elseif self.hoveredParameter then
                self:stepParameter(self.hoveredParameter, delta, isFast)
            end
        end
        return true
    end

    if isDown and isLMB then
        local sb = self.profileScrollbar
        if sb and self.oemTab == 4 and not self.isSaveModalOpen
            and posX >= sb.x and posX <= (sb.x + sb.w)
            and posY >= sb.y and posY <= (sb.y + sb.h) then
            self.isDraggingProfileScroll = true
            if posY >= sb.thumbY and posY <= (sb.thumbY + sb.thumbH) then
                self.profileScrollGrabOffsetY = posY - (sb.thumbY + sb.thumbH * 0.5)
            else
                self.profileScrollGrabOffsetY = 0
                self:updateProfileScrollFromMouse(posY)
            end
            return true
        end

        for _, slider in ipairs(self.sliders) do
            if posX >= slider.x and posX <= (slider.x + slider.w)
                and posY >= slider.y and posY <= (slider.y + slider.h) then
                self.draggingSlider = slider
                self:updateSliderFromMouse(slider, posX)
                return true
            end
        end

        for _, btn in ipairs(self.buttons) do
            if posX >= btn.x and posX <= btn.x + btn.w and posY >= btn.y and posY <= btn.y + btn.h then
                if btn.callback then
                    btn.callback()
                end
                return true
            end
        end

        if insideGUI then
            self.isDraggingTablet = true
            self.dragStartX = posX
            self.dragStartY = posY
            self.dragInitialTabletX = self.ui.x
            self.dragInitialTabletY = self.ui.y
            self.hasMovedTablet = false
            self.isNearDock = false
            return true
        end
    end

    if insideGUI then
        return true
    end

    -- Allow dragging and clicking small HUD even while terminal is open
    if g_realisticHarvestManager and g_realisticHarvestManager.hud then
        local hud = g_realisticHarvestManager.hud
        if hud.isDragging or (hud.isMouseOver and hud:isMouseOver(posX, posY)) then
            return false
        end
    end

    if isDown or isUp then
        return true
    end
end

function RH_CombineTerminalController:handleWheelScroll(direction, posX, posY)
    local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
    if self.oemTab == 4 and not self.isSaveModalOpen then
        local step = isFast and 3 or 1
        self:scrollProfilesList((direction > 0) and -step or step)
        return
    end
    if not self.hoveredParameter then return end
    self:stepParameter(self.hoveredParameter, direction, isFast)
end

rhm_log("RHM [UI]: [OK] RH_CombineTerminalController (802x640 OEM) loaded")
