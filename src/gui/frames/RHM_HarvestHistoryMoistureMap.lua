-- ============================================================================
-- RHM_HarvestHistoryMoistureMap.lua
-- Realistic Harvesting Mod - Shared Interactive Moisture Heatmap Frame
-- ============================================================================
-- EN: TabbedMenuFrameElement hosting the native IngameMap + floating sidebar
--     legend for both the mod's Shift+J menu and the ESC In-Game Menu.
--     Displays two qualitative heatmap layers (Crop Moisture & Soil Moisture)
--     without revealing exact % numbers on the map overview.
-- UA: Фрейм TabbedMenuFrameElement із нативною картою IngameMap та бічною
--     панеллю легенди, що працює як у меню Shift+J, так і у вкладці ESC-меню.
--     Показує два якісні шари (вологість культур та ґрунту) без точних цифр.
-- ============================================================================

RHM_HarvestHistoryMoistureMap = {}
local HarvestHistoryMoistureMap_mt = Class(RHM_HarvestHistoryMoistureMap, TabbedMenuFrameElement)

local function safeL10n(key, fallback)
    if g_i18n and g_i18n.hasText and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback or key
end

local function setRoundColor(elem, r, g, b, a)
    if elem == nil then
        return
    end
    if elem.color ~= nil then
        elem.color[1] = r
        elem.color[2] = g
        elem.color[3] = b
        elem.color[4] = a or 1.0
    elseif elem.setImageColor ~= nil then
        elem:setImageColor(nil, r, g, b, a or 1.0)
    end
end

local MICRO_TAG_KEYS = {
    lowland = "rhm_probe_micro_hollow",
    hilltop = "rhm_probe_micro_ridge",
    north_slope = "rhm_probe_micro_north",
    south_slope = "rhm_probe_micro_south",
    flat = "rhm_probe_micro_open",
}

function RHM_HarvestHistoryMoistureMap.new(l18n)
    local self = TabbedMenuFrameElement.new(nil, HarvestHistoryMoistureMap_mt)
    self.l18n = l18n
    self.activeLayer = RHM_MoistureMap and RHM_MoistureMap.LAYER_CROP or 1
    self.statusRefreshTimer = 0
    self.cursorRefreshTimer = 0
    self.isPanelCollapsed = false
    self._hoveredTier = 0
    self._collapseOpenX = nil
    self._collapseOpenY = nil
    return self
end

function RHM_HarvestHistoryMoistureMap:bindIngameMap()
    if self.ingameMap == nil or g_currentMission == nil then
        return false
    end

    local hudMap = (g_currentMission.hud and g_currentMission.hud.getIngameMap and g_currentMission.hud:getIngameMap())
        or (g_currentMission.hud and g_currentMission.hud.ingameMap)
        or (g_inGameMenu and g_inGameMenu.pageMapOverview and g_inGameMenu.pageMapOverview.ingameMap and g_inGameMenu.pageMapOverview.ingameMap.ingameMap)

    if hudMap ~= nil then
        self.ingameMap:setIngameMap(hudMap)
        self.ingameMap.target = self
        self.ingameMap.onDrawPreIngameMapCallback = self.onDrawPreIngameMap
        self.ingameMap.onDrawPostIngameMapCallback = self.onDrawPostIngameMap

        local terrainNode = g_currentMission.terrainRootNode or g_terrainNode
        local terrainSize = (hudMap.worldSizeX ~= nil and hudMap.worldSizeX > 0 and hudMap.worldSizeX)
            or (g_currentMission.terrainSize ~= nil and g_currentMission.terrainSize > 0 and g_currentMission.terrainSize)
            or (terrainNode ~= nil and getTerrainSize ~= nil and getTerrainSize(terrainNode))
            or 2048
        if type(terrainSize) ~= "number" or terrainSize <= 0 then
            terrainSize = 2048
        end
        self.ingameMap:setTerrainSize(terrainSize)
        return true
    end
    return false
end

function RHM_HarvestHistoryMoistureMap:initialize()
    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    self.activeLayer = (mapMgr and mapMgr.activeLayer) or (RHM_MoistureMap and RHM_MoistureMap.LAYER_CROP) or 1
    self.statusRefreshTimer = 0
    self:bindIngameMap()
end

function RHM_HarvestHistoryMoistureMap:onGuiSetupFinished()
    RHM_HarvestHistoryMoistureMap:superClass().onGuiSetupFinished(self)
end

function RHM_HarvestHistoryMoistureMap:onFrameOpen()
    RHM_HarvestHistoryMoistureMap:superClass().onFrameOpen(self)

    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mapMgr and mapMgr.activeLayer then
        self.activeLayer = mapMgr.activeLayer
    end

    -- Bind native HUD IngameMap component for fullscreen panning, zooming, and hotspots
    if self.ingameMap ~= nil then
        self:bindIngameMap()
        if self.ingameMap.ingameMap ~= nil then
            self.ingameMap:onOpen()
            if self.ingameMap.registerActionEvents then
                self.ingameMap:registerActionEvents()
            end
        end
        self:updateCursorDeadzones()
    end

    self:refreshSidebarVisuals()
    if mapMgr ~= nil then
        mapMgr:ensureUpToDate(self.activeLayer, false)
    end
    self:refreshStatusText()
    self.statusRefreshTimer = 0
    self.cursorRefreshTimer = 0
    self:refreshCursorReadout()
end

function RHM_HarvestHistoryMoistureMap:onFrameClose()
    if self.ingameMap ~= nil and self.ingameMap.ingameMap ~= nil and self.ingameMap.onClose ~= nil then
        self.ingameMap:onClose()
    end
    RHM_HarvestHistoryMoistureMap:superClass().onFrameClose(self)
end

function RHM_HarvestHistoryMoistureMap:updateCursorDeadzones()
    if self.ingameMap == nil or self.ingameMap.clearCursorDeadzones == nil then
        return
    end
    self.ingameMap:clearCursorDeadzones()

    -- Keep clicks on the left filter drawer (when expanded) from dragging the map
    if (not self.isPanelCollapsed) and self.sidePanel ~= nil and self.sidePanel.absPosition ~= nil and self.sidePanel.absSize ~= nil then
        self.ingameMap:addCursorDeadzone(
            self.sidePanel.absPosition[1],
            self.sidePanel.absPosition[2],
            self.sidePanel.absSize[1],
            self.sidePanel.absSize[2]
        )
    end
    -- Always protect the collapse handle tab
    if self.collapseHandle ~= nil and self.collapseHandle.absPosition ~= nil and self.collapseHandle.absSize ~= nil then
        self.ingameMap:addCursorDeadzone(
            self.collapseHandle.absPosition[1],
            self.collapseHandle.absPosition[2],
            self.collapseHandle.absSize[1],
            self.collapseHandle.absSize[2]
        )
    end
    -- Protect left TabbedMenu tab rail and bottom action button bar
    self.ingameMap:addCursorDeadzone(0.0, 0.0, 0.09, 1.0)
    self.ingameMap:addCursorDeadzone(0.0, 0.0, 1.0, 0.085)
end

function RHM_HarvestHistoryMoistureMap:update(dt)
    RHM_HarvestHistoryMoistureMap:superClass().update(self, dt)

    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mapMgr ~= nil then
        mapMgr:update(dt)
    end

    self.statusRefreshTimer = (self.statusRefreshTimer or 0) + (dt or 0)
    if self.statusRefreshTimer >= 200 then
        self.statusRefreshTimer = 0
        self:refreshStatusText()
    end

    self.cursorRefreshTimer = (self.cursorRefreshTimer or 0) + (dt or 0)
    if self.cursorRefreshTimer >= 50 then
        self.cursorRefreshTimer = 0
        self:refreshCursorReadout()
    end
end

function RHM_HarvestHistoryMoistureMap:onDrawPreIngameMap(element, ingameMap)
    if ingameMap == nil then
        self:bindIngameMap()
    end
end

function RHM_HarvestHistoryMoistureMap:onDrawPostIngameMap(element, ingameMap)
    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mapMgr ~= nil then
        mapMgr:drawOverlay(ingameMap)
    end
end

function RHM_HarvestHistoryMoistureMap:applyHoveredTier(tier)
    local target = tier or 0
    if self._hoveredTier == target then
        return
    end
    self._hoveredTier = target

    for i = 1, 5 do
        local bg = self["legendRowBg" .. i]
        local lbl = self["legendLabel" .. i]
        if i == target then
            setRoundColor(bg, 0.38, 0.62, 0.02, 1.0)
            if lbl and lbl.setTextColor then
                lbl:setTextColor(0.02, 0.025, 0.02, 1.0)
            end
        else
            setRoundColor(bg, 0.032, 0.034, 0.031, 1.0)
            if lbl and lbl.setTextColor then
                lbl:setTextColor(0.95, 0.96, 0.94, 1.0)
            end
        end
    end
end

function RHM_HarvestHistoryMoistureMap:refreshSidebarVisuals()
    local isSoil = (self.activeLayer == (RHM_MoistureMap and RHM_MoistureMap.LAYER_SOIL or 2))

    if self.layerTitleText then
        local titleKey = isSoil and "rhm_map_layer_soil" or "rhm_map_layer_crop"
        self.layerTitleText:setText(safeL10n(titleKey, isSoil and "Soil Moisture" or "Surface Moisture"))
    end

    if self.layerDot1 then
        if isSoil then
            setRoundColor(self.layerDot1, 0.16, 0.17, 0.16, 1.0)
        else
            setRoundColor(self.layerDot1, 0.38, 0.62, 0.02, 1.0)
        end
    end
    if self.layerDot2 then
        if isSoil then
            setRoundColor(self.layerDot2, 0.38, 0.62, 0.02, 1.0)
        else
            setRoundColor(self.layerDot2, 0.16, 0.17, 0.16, 1.0)
        end
    end

    if self.layerHintText then
        local hintKey = isSoil and "rhm_map_soil_hint" or "rhm_map_crop_hint"
        self.layerHintText:setText(safeL10n(hintKey, ""))
    end

    local prefix = isSoil and "rhm_map_soil_tier_" or "rhm_map_crop_tier_"
    for tier = 1, 5 do
        local swatch = self["legendSwatch" .. tier]
        local label = self["legendLabel" .. tier]
        local col = RHM_MoistureMap and RHM_MoistureMap.getTierColor(self.activeLayer, tier) or { 0.5, 0.5, 0.5 }
        setRoundColor(swatch, col[1], col[2], col[3], 1.0)
        if label then
            label:setText(safeL10n(prefix .. tier, ""))
        end
    end

    self._hoveredTier = -1
    self:applyHoveredTier(0)
end

function RHM_HarvestHistoryMoistureMap:refreshStatusText()
    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    local isSoil = (self.activeLayer == (RHM_MoistureMap and RHM_MoistureMap.LAYER_SOIL or 2))

    if self.conditionText then
        local condKey = (mapMgr and mapMgr.getQualitativeConditionKey and mapMgr:getQualitativeConditionKey()) or "rhm_map_cond_dry"
        self.conditionText:setText(safeL10n(condKey, ""))
    end

    if mapMgr == nil or not mapMgr:isMoistureEnabled() then
        if self.statusText then
            self.statusText:setText(safeL10n("rhm_map_status_disabled", "Moisture disabled"))
        end
        if self.noticeBox and self.noticeText then
            self.noticeText:setText(safeL10n("rhm_map_status_disabled", "Moisture disabled"))
            self.noticeBox:setVisible(true)
        end
        return
    end

    if mapMgr:isUsingExternalSource() and not isSoil then
        if self.noticeBox and self.noticeText then
            self.noticeText:setText(safeL10n("rhm_map_status_external", "External moisture source active"))
            self.noticeBox:setVisible(true)
        end
    elseif self.noticeBox then
        self.noticeBox:setVisible(false)
    end

    if self.statusText then
        if not mapMgr.isInitialized then
            self.statusText:setText(safeL10n("rhm_map_status_initializing", "Initializing map..."))
        elseif mapMgr.isBaking or mapMgr._visGenerating then
            local pct = mapMgr._visGenerating and 99 or math.floor((mapMgr:getBakeProgress() or 0) * 100 + 0.5)
            local fmt = safeL10n("rhm_map_status_updating", "Updating... %d%%")
            self.statusText:setText(string.format(fmt, pct))
        elseif not mapMgr.hasBakedOnce then
            local fmt = safeL10n("rhm_map_status_updating", "Updating... %d%%")
            self.statusText:setText(string.format(fmt, 0))
        elseif (mapMgr._bakeFieldCells or 0) == 0 then
            self.statusText:setText(safeL10n("rhm_map_status_no_fields", "No field data detected"))
        else
            self.statusText:setText(safeL10n("rhm_map_status_ready", "Heatmap up to date"))
        end
    end
end

function RHM_HarvestHistoryMoistureMap:refreshCursorReadout()
    local microLbl = safeL10n("rhm_probe_lbl_micro", "Microclimate")

    if self.cursorMicroLabel then
        self.cursorMicroLabel:setText(microLbl)
    end

    local function setNeutral()
        if self.cursorMicroText then
            self.cursorMicroText:setText(self.cursorMicroLabel and "--" or (microLbl .. ": --"))
        end
        if self.cursorSwatch then
            self.cursorSwatch:setVisible(false)
        end
        if self.cursorZoneText then
            self.cursorZoneText:setText("")
        end
        self:applyHoveredTier(0)
    end

    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mapMgr == nil or not mapMgr:isMoistureEnabled() or self.ingameMap == nil or self.ingameMap.ingameMap == nil then
        setNeutral()
        return
    end

    local layout = self.ingameMap.ingameMap.fullScreenLayout
    if layout == nil or layout.getMapSize == nil or layout.getMapPosition == nil then
        setNeutral()
        return
    end

    local mx, my
    if self.ingameMap.isCursorActive and self.ingameMap.cursorElement ~= nil
        and self.ingameMap.cursorElement.absPosition ~= nil and self.ingameMap.cursorElement.absSize ~= nil then
        local cPos = self.ingameMap.cursorElement.absPosition
        local cSize = self.ingameMap.cursorElement.absSize
        mx = cPos[1] + cSize[1] * 0.5
        my = cPos[2] + cSize[2] * 0.5
    else
        local idx = self.ingameMap.lastInputIndex or 0
        mx = (g_lastMousePosX ~= nil and g_lastMousePosX) or (self.ingameMap.lastInputPosX and self.ingameMap.lastInputPosX[idx])
        my = (g_lastMousePosY ~= nil and g_lastMousePosY) or (self.ingameMap.lastInputPosY and self.ingameMap.lastInputPosY[idx])
    end

    if mx == nil or my == nil then
        setNeutral()
        return
    end

    if self.ingameMap.isInputInDeadzones ~= nil and self.ingameMap:isInputInDeadzones(mx, my) then
        setNeutral()
        return
    end

    if (not self.isPanelCollapsed) and self.sidePanel ~= nil and self.sidePanel.absPosition ~= nil and self.sidePanel.absSize ~= nil then
        local spX, spY = self.sidePanel.absPosition[1], self.sidePanel.absPosition[2]
        local spW, spH = self.sidePanel.absSize[1], self.sidePanel.absSize[2]
        if mx >= spX and mx <= spX + spW and my >= spY and my <= spY + spH then
            setNeutral()
            return
        end
    end
    if self.collapseHandle ~= nil and self.collapseHandle.absPosition ~= nil and self.collapseHandle.absSize ~= nil then
        local chX, chY = self.collapseHandle.absPosition[1], self.collapseHandle.absPosition[2]
        local chW, chH = self.collapseHandle.absSize[1], self.collapseHandle.absSize[2]
        if mx >= chX and mx <= chX + chW and my >= chY and my <= chY + chH then
            setNeutral()
            return
        end
    end

    local mapW, mapH = layout:getMapSize()
    local mapX, mapY = layout:getMapPosition()
    local extOffX = self.ingameMap.ingameMap.mapExtensionOffsetX or 0.25
    local extOffZ = self.ingameMap.ingameMap.mapExtensionOffsetZ or 0.25
    local extScale = self.ingameMap.ingameMap.mapExtensionScaleFactor or 0.5

    local playX = mapX + mapW * extOffX
    local playY = mapY + mapH * extOffZ
    local playW = mapW * extScale
    local playH = mapH * extScale
    if playW <= 0 or playH <= 0 then
        setNeutral()
        return
    end

    local u = (mx - playX) / playW
    local v = 1.0 - (my - playY) / playH
    if u < 0.0 or u > 1.0 or v < 0.0 or v > 1.0 then
        setNeutral()
        return
    end

    local terrainSize = mapMgr.terrainSize or 2048
    local halfSize = terrainSize * 0.5
    local wx = -halfSize + u * terrainSize
    local wz = -halfSize + v * terrainSize

    local onField, microTag, tier, level = mapMgr:inspectWorldPos(wx, wz, self.activeLayer)
    if not onField then
        setNeutral()
        return
    end

    local tagKey = MICRO_TAG_KEYS[microTag] or "rhm_probe_micro_open"
    local microText = safeL10n(tagKey, microTag or "Open Field")
    if self.cursorMicroText then
        self.cursorMicroText:setText(self.cursorMicroLabel and microText or (microLbl .. ": " .. microText))
    end

    local col = RHM_MoistureMap.getGradientColor(self.activeLayer, level)
    if self.cursorSwatch then
        setRoundColor(self.cursorSwatch, col[1], col[2], col[3], 1.0)
        self.cursorSwatch:setVisible(true)
    end

    local isSoil = (self.activeLayer == (RHM_MoistureMap and RHM_MoistureMap.LAYER_SOIL or 2))
    local zoneKey = (isSoil and "rhm_map_soil_tier_" or "rhm_map_crop_tier_") .. tostring(tier or 1)
    if self.cursorZoneText then
        self.cursorZoneText:setText(safeL10n(zoneKey, ""))
    end
    self:applyHoveredTier(tier)
end

function RHM_HarvestHistoryMoistureMap:updateData()
    self:refreshSidebarVisuals()
    self:refreshStatusText()
    self:refreshCursorReadout()
end

function RHM_HarvestHistoryMoistureMap:onClickToggleLayer()
    local cropLayer = RHM_MoistureMap and RHM_MoistureMap.LAYER_CROP or 1
    local soilLayer = RHM_MoistureMap and RHM_MoistureMap.LAYER_SOIL or 2
    local nextLayer = (self.activeLayer == cropLayer) and soilLayer or cropLayer
    self:selectLayer(nextLayer)
end

function RHM_HarvestHistoryMoistureMap:onClickToggleSidebar()
    if self.collapseHandle ~= nil and self._collapseOpenX == nil and self.collapseHandle.position ~= nil then
        self._collapseOpenX = self.collapseHandle.position[1]
        self._collapseOpenY = self.collapseHandle.position[2]
    end

    self.isPanelCollapsed = not self.isPanelCollapsed
    if self.sidePanel ~= nil then
        self.sidePanel:setVisible(not self.isPanelCollapsed)
    end

    if self.collapseHandle ~= nil and self.collapseHandle.setPosition ~= nil then
        local targetX = self.isPanelCollapsed and 0 or (self._collapseOpenX or 0)
        local targetY = self._collapseOpenY or (self.collapseHandle.position and self.collapseHandle.position[2]) or 0
        self.collapseHandle:setPosition(targetX, targetY)
    end

    if self.collapseArrow ~= nil and self.collapseArrow.setImageSlice ~= nil then
        self.collapseArrow:setImageSlice(nil, self.isPanelCollapsed and "rhmUi.glyph_arrow_right" or "rhmUi.glyph_arrow_left")
    end

    self:updateCursorDeadzones()
end

function RHM_HarvestHistoryMoistureMap:onClickLayerCrop()
    self:selectLayer(RHM_MoistureMap and RHM_MoistureMap.LAYER_CROP or 1)
end

function RHM_HarvestHistoryMoistureMap:onClickLayerSoil()
    self:selectLayer(RHM_MoistureMap and RHM_MoistureMap.LAYER_SOIL or 2)
end

function RHM_HarvestHistoryMoistureMap:selectLayer(layer)
    self.activeLayer = layer
    self:refreshSidebarVisuals()
    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mapMgr ~= nil then
        mapMgr:ensureUpToDate(layer, false)
    end
    self:refreshStatusText()
    self:refreshCursorReadout()
end

function RHM_HarvestHistoryMoistureMap:onClickRefreshMap()
    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mapMgr ~= nil then
        mapMgr:ensureUpToDate(self.activeLayer, true)
    end
    self:refreshStatusText()
end
