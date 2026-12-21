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
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner ~= nil and scanner.setForeground ~= nil then
        scanner:setForeground(true)
    end
    if mapMgr ~= nil then
        if mapMgr.setMenuOpen ~= nil then
            mapMgr:setMenuOpen(true)
        end
        mapMgr:ensureUpToDate(self.activeLayer, false)
    end
    self:refreshStatusText()
    self:updateRefreshButtonState()
    self.statusRefreshTimer = 0
    self._wasStatusBusy = nil
    self.cursorRefreshTimer = 0
    self._lastInspectKey = nil
    self._lastInspectTimeMs = 0
    self._lastMoistReadoutKey = nil
    self:refreshCursorReadout()
end

function RHM_HarvestHistoryMoistureMap:onFrameClose()
    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mapMgr ~= nil and mapMgr.setMenuOpen ~= nil then
        mapMgr:setMenuOpen(false)
    end
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner ~= nil and scanner.setForeground ~= nil then
        scanner:setForeground(false)
    end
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
    local diag = RHM_DiagnosticTool
    local t0 = (diag and diag.isPerfEnabled == true and getTimeSec ~= nil) and getTimeSec() or nil

    RHM_HarvestHistoryMoistureMap:superClass().update(self, dt)

    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner ~= nil and scanner.update ~= nil then
        scanner:update(dt)
    end

    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mapMgr ~= nil then
        mapMgr:update(dt)
    end

    local isStatusBusy = self:isAnyScanBusy()
    if isStatusBusy ~= self._wasStatusBusy then
        self._wasStatusBusy = isStatusBusy
        self.statusRefreshTimer = 0
        self:refreshStatusText()
        self:updateRefreshButtonState(isStatusBusy)
    elseif isStatusBusy then
        self.statusRefreshTimer = (self.statusRefreshTimer or 0) + (dt or 0)
        if self.statusRefreshTimer >= 200 then
            self.statusRefreshTimer = 0
            self:refreshStatusText()
            self:updateRefreshButtonState(isStatusBusy)
        end
    end

    self.cursorRefreshTimer = (self.cursorRefreshTimer or 0) + (dt or 0)
    if self.cursorRefreshTimer >= 120 then
        self.cursorRefreshTimer = 0
        self:refreshCursorReadout()
    end

    if t0 ~= nil then
        diag.perfSample("mapGui", (getTimeSec() - t0) * 1000.0)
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
    local layer = self.activeLayer or 1
    local isSoil = (layer == (RHM_MoistureMap and RHM_MoistureMap.LAYER_SOIL or 2))
    local isFields = (layer == (RHM_MoistureMap and RHM_MoistureMap.LAYER_FIELDS or 3))

    if self.layerTitleText then
        local titleKey = isFields and "rhm_map_layer_fields" or (isSoil and "rhm_map_layer_soil" or "rhm_map_layer_crop")
        local fallback = isFields and "My Fields" or (isSoil and "Soil Moisture" or "Surface Moisture")
        self.layerTitleText:setText(safeL10n(titleKey, fallback))
    end

    local dots = { self.layerDot1, self.layerDot2, self.layerDot3 }
    for idx = 1, 3 do
        if dots[idx] then
            if idx == layer then
                setRoundColor(dots[idx], 0.38, 0.62, 0.02, 1.0)
            else
                setRoundColor(dots[idx], 0.16, 0.17, 0.16, 1.0)
            end
        end
    end

    if self.layerHintText then
        local hintKey = isFields and "rhm_map_fields_hint" or (isSoil and "rhm_map_soil_hint" or "rhm_map_crop_hint")
        self.layerHintText:setText(safeL10n(hintKey, ""))
    end

    if self.probeTipText then
        local tipKey = isFields and "rhm_map_fields_tip" or "rhm_map_probe_tip"
        self.probeTipText:setText(safeL10n(tipKey, ""))
    end

    if self.cursorBox then self.cursorBox:setVisible(not isFields) end
    if self.conditionsBox then self.conditionsBox:setVisible(not isFields) end
    if self.fieldInspectorBox then self.fieldInspectorBox:setVisible(isFields) end
    if self.legendRow5 then self.legendRow5:setVisible(not isFields) end

    if isFields then
        local catKeys = {
            "rhm_map_field_cat_single",
            "rhm_map_field_cat_merged",
            "rhm_map_field_cat_custom",
            "rhm_map_field_cat_contract"
        }
        local catFallbacks = { "Single Field", "Merged Fields", "Plowed Plot", "Active Contract" }
        for cat = 1, 4 do
            local swatch = self["legendSwatch" .. cat]
            local label = self["legendLabel" .. cat]
            local col = RHM_MoistureMap and RHM_MoistureMap.getTierColor(layer, cat) or { 0.5, 0.5, 0.5 }
            setRoundColor(swatch, col[1], col[2], col[3], 1.0)
            if label then
                label:setText(safeL10n(catKeys[cat], catFallbacks[cat]))
            end
        end
    else
        local prefix = isSoil and "rhm_map_soil_tier_" or "rhm_map_crop_tier_"
        for tier = 1, 5 do
            local swatch = self["legendSwatch" .. tier]
            local label = self["legendLabel" .. tier]
            local col = RHM_MoistureMap and RHM_MoistureMap.getTierColor(layer, tier) or { 0.5, 0.5, 0.5 }
            setRoundColor(swatch, col[1], col[2], col[3], 1.0)
            if label then
                label:setText(safeL10n(prefix .. tier, ""))
            end
        end
    end

    self._hoveredTier = -1
    self:applyHoveredTier(0)
end

function RHM_HarvestHistoryMoistureMap:refreshStatusText()
    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    local layer = self.activeLayer or 1
    local isSoil = (layer == (RHM_MoistureMap and RHM_MoistureMap.LAYER_SOIL or 2))
    local isFields = (layer == (RHM_MoistureMap and RHM_MoistureMap.LAYER_FIELDS or 3))

    if isFields then
        if self.noticeBox then
            self.noticeBox:setVisible(false)
        end
        return
    end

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
        local nKey = "neutral:" .. tostring(self.activeLayer or 1)
        if self._lastMoistReadoutKey == nKey then
            return
        end
        self._lastMoistReadoutKey = nKey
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
    local isFieldsLayer = ((self.activeLayer or 1) == (RHM_MoistureMap and RHM_MoistureMap.LAYER_FIELDS or 3))

    if isFieldsLayer then
        local sys = (RHM_UnitConverter and RHM_UnitConverter.getActiveSystem and RHM_UnitConverter.getActiveSystem()) or 1
        local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
        local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
        local nowMs = g_time or 0

        local function showFarmFieldSummary()
            local scanVer = (scanner and scanner.clientScanVersion) or 0
            local scanPct = (scanner and scanner:isClientScanning()) and math.floor((scanner:getClientScanProgress() or 0) * 100 + 0.5) or -1
            local sKey = string.format("summary:%d:%d", scanVer, scanPct)
            if self._lastInspectKey == sKey and (nowMs - (self._lastInspectTimeMs or 0)) < 1000 then
                return
            end
            self._lastInspectKey = sKey
            self._lastInspectTimeMs = nowMs
            self:applyHoveredTier(0)
            if self.fieldInspectorTitle then
                self.fieldInspectorTitle:setText(safeL10n("rhm_map_inspector_title", "FIELD INSPECTOR"))
            end
            if scanner == nil or scanner:isClientScanning() then
                local pct = scanner and math.floor((scanner:getClientScanProgress() or 0) * 100 + 0.5) or 0
                if self.fieldInspectorHeader then
                    self.fieldInspectorHeader:setText(safeL10n("rhm_map_field_summary_title", "Farm Overview"))
                end
                if self.fieldInspectorArea then
                    self.fieldInspectorArea:setText(string.format(safeL10n("rhm_map_fields_scanning", "Scanning fields... %d%%"), pct))
                end
                if self.fieldInspectorCrops then
                    self.fieldInspectorCrops:setText(safeL10n("rhm_map_fields_hover_prompt", "Hover any highlighted field to inspect real area and planted crops."))
                end
                return
            end

            local sum = scanner.clientSummary or {}
            if self.fieldInspectorHeader then
                self.fieldInspectorHeader:setText(safeL10n("rhm_map_field_summary_title", "Farm Overview"))
            end
            if self.fieldInspectorArea then
                local totalAreaStr = RHM_UnitConverter.formatArea(sum.totalRealAreaHa or 0, sys)
                self.fieldInspectorArea:setText(string.format(safeL10n("rhm_map_fields_summary_line", "%d Fields (%d Merged) | %s"),
                    sum.totalFields or 0, sum.mergedCount or 0, totalAreaStr))
            end
            if self.fieldInspectorCrops then
                local lines = {}
                if (sum.ownedRealAreaHa or 0) > 0.01 then
                    table.insert(lines, string.format("%s: %s", safeL10n("rhm_fields_owned", "Owned"), RHM_UnitConverter.formatArea(sum.ownedRealAreaHa, sys)))
                end
                if (sum.contractCount or 0) > 0 then
                    table.insert(lines, string.format("%s (%d): %s", safeL10n("rhm_fields_contract", "Contract"), sum.contractCount, RHM_UnitConverter.formatArea(sum.contractRealAreaHa or 0, sys)))
                end
                table.insert(lines, safeL10n("rhm_map_fields_hover_prompt", "Hover any highlighted field to inspect real area and planted crops."))
                self.fieldInspectorCrops:setText(table.concat(lines, "\n"))
            end
        end

        if mapMgr == nil or self.ingameMap == nil or self.ingameMap.ingameMap == nil or scanner == nil then
            showFarmFieldSummary()
            return
        end

        local layout = self.ingameMap.ingameMap.fullScreenLayout
        if layout == nil or layout.getMapSize == nil or layout.getMapPosition == nil then
            showFarmFieldSummary()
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
            showFarmFieldSummary()
            return
        end
        if self.ingameMap.isInputInDeadzones ~= nil and self.ingameMap:isInputInDeadzones(mx, my) then
            showFarmFieldSummary()
            return
        end
        if (not self.isPanelCollapsed) and self.sidePanel ~= nil and self.sidePanel.absPosition ~= nil and self.sidePanel.absSize ~= nil then
            local spX, spY = self.sidePanel.absPosition[1], self.sidePanel.absPosition[2]
            local spW, spH = self.sidePanel.absSize[1], self.sidePanel.absSize[2]
            if mx >= spX and mx <= spX + spW and my >= spY and my <= spY + spH then
                showFarmFieldSummary()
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
            showFarmFieldSummary()
            return
        end

        local u = (mx - playX) / playW
        local v = 1.0 - (my - playY) / playH
        if u < 0.0 or u > 1.0 or v < 0.0 or v > 1.0 then
            showFarmFieldSummary()
            return
        end

        local tSize = scanner.terrainSize or mapMgr.terrainSize or 2048
        local wx = -tSize * 0.5 + u * tSize
        local wz = -tSize * 0.5 + v * tSize
        local comp = scanner:getClientComponentAtWorldPos(wx, wz)
        if comp == nil then
            showFarmFieldSummary()
            return
        end

        local cKey = string.format("comp:%d:%d", comp.id or 0, scanner.clientScanVersion or 0)
        if self._lastInspectKey == cKey and (nowMs - (self._lastInspectTimeMs or 0)) < 1000 then
            return
        end
        self._lastInspectKey = cKey
        self._lastInspectTimeMs = nowMs

        local cat = RHM_MoistureMap and RHM_MoistureMap.getFieldCategory(comp) or 1
        self:applyHoveredTier(cat)

        if self.fieldInspectorHeader then
            local hdrStr = ""
            if comp.isCustom then
                hdrStr = string.format(safeL10n("rhm_map_field_custom_fmt", "Custom Field #%d"), comp.customIndex or 1)
            elseif #comp.memberFieldIds > 1 then
                hdrStr = string.format("%s (%s)", string.format(safeL10n("rhm_field_format", "Field %d"), comp.masterFieldId), table.concat(comp.memberFieldIds, ", "))
            else
                hdrStr = string.format(safeL10n("rhm_field_format", "Field %d"), comp.masterFieldId)
            end
            if comp.isContract then
                hdrStr = hdrStr .. " [" .. safeL10n("rhm_fields_contract", "Contract") .. "]"
            end
            self.fieldInspectorHeader:setText(hdrStr)
        end

        if self.fieldInspectorArea then
            local realStr = RHM_UnitConverter.formatArea(comp.realAreaHa or 0, sys)
            local diffHa = (comp.realAreaHa or 0) - (comp.baseXmlAreaHa or 0)
            if (not comp.isCustom) and (comp.baseXmlAreaHa or 0) > 0.05 and diffHa > 0.15 then
                self.fieldInspectorArea:setText(string.format("%s: %s (+%s)",
                    safeL10n("rhm_col_area", "Area"), realStr, RHM_UnitConverter.formatArea(diffHa, sys)))
            else
                self.fieldInspectorArea:setText(string.format("%s: %s", safeL10n("rhm_col_area", "Area"), realStr))
            end
        end

        if self.fieldInspectorCrops then
            local allCrops = {}
            for _, cInfo in pairs(comp.crops or {}) do
                if cInfo.stateKey ~= "cut" and cInfo.stateKey ~= "bare" then
                    table.insert(allCrops, cInfo)
                end
            end
            table.sort(allCrops, function(a, b) return (a.totalAreaHa or 0) > (b.totalAreaHa or 0) end)

            local cropList = {}
            for idx, cInfo in ipairs(allCrops) do
                local sig = (RHM_FieldScanner and RHM_FieldScanner.isSignificantCropPatch)
                    and RHM_FieldScanner.isSignificantCropPatch(cInfo.totalAreaHa, comp.realAreaHa, idx == 1)
                    or ((cInfo.totalAreaHa or 0) >= 0.02)
                if sig then
                    table.insert(cropList, cInfo)
                end
            end

            local lines = {}
            local maxLines = math.min(#cropList, 4)
            local farmId = scanner.clientFarmId or 1
            local farmData = (tracker ~= nil and tracker.getFarmData ~= nil) and tracker:getFarmData(farmId) or nil
            local fieldStats = farmData and farmData.fieldStats or nil
            for i = 1, maxLines do
                local c = cropList[i]
                local cAreaStr = RHM_UnitConverter.formatArea(c.totalAreaHa or 0, sys)
                local cropTitle = (RHM_FieldScanner and RHM_FieldScanner.sanitizeCropTitle)
                    and RHM_FieldScanner.sanitizeCropTitle(c.title, c.cropName)
                    or (c.title or c.cropName)
                local stText = safeL10n("rhm_map_crop_state_" .. tostring(c.stateKey or "growing"), tostring(c.stateKey or ""))
                if c.stateKey == "ready" and tracker ~= nil then
                    local cropUpper = string.upper(tostring(c.cropName or c.cropKey or ""))
                    local harvHa = 0
                    if fieldStats ~= nil then
                        if comp.memberFieldIds ~= nil and #comp.memberFieldIds > 0 then
                            for _, mFid in ipairs(comp.memberFieldIds) do
                                local fs = fieldStats[mFid]
                                if fs ~= nil and string.upper(tostring(fs.lastCropName or fs.lastCrop or "")) == cropUpper then
                                    harvHa = harvHa + (fs.harvestedAreaHa or 0)
                                end
                            end
                        elseif comp.masterFieldId ~= nil and comp.masterFieldId ~= 0 then
                            local fs = fieldStats[comp.masterFieldId]
                            if fs ~= nil and string.upper(tostring(fs.lastCropName or fs.lastCrop or "")) == cropUpper then
                                harvHa = fs.harvestedAreaHa or 0
                            end
                        end
                    end
                    if harvHa >= 0.04 or (c.cutAreaHa or 0) >= 0.04 then
                        local livePct, _, liveRemHa = tracker:getFieldHarvestProgress(farmId, comp.masterFieldId, c.cropName, harvHa)
                        local remStr = RHM_UnitConverter.formatArea(liveRemHa or c.harvestableAreaHa or c.totalAreaHa or 0, sys)
                        table.insert(lines, string.format("%s - %s (%.0f%% | %s)", cropTitle, cAreaStr, livePct, remStr))
                    else
                        table.insert(lines, string.format("%s - %s (%s)", cropTitle, cAreaStr, stText))
                    end
                else
                    table.insert(lines, string.format("%s - %s (%s)", cropTitle, cAreaStr, stText))
                end
            end
            if #lines == 0 then
                table.insert(lines, safeL10n("rhm_map_crop_state_bare", "Tilled / Bare Soil"))
            end
            self.fieldInspectorCrops:setText(table.concat(lines, "\n"))
        end
        return
    end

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

    local mStep = mapMgr.step or 4.0
    local mGx = math.floor((wx + halfSize) / mStep)
    local mGz = math.floor((wz + halfSize) / mStep)
    local mKey = string.format("m:%d:%d:%d:%d", self.activeLayer or 1, mGx, mGz, mapMgr.lastBakeTimeMs or 0)
    if self._lastMoistReadoutKey == mKey then
        return
    end
    self._lastMoistReadoutKey = mKey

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

function RHM_HarvestHistoryMoistureMap:onClickPrevLayer()
    local cur = self.activeLayer or 1
    local count = (RHM_MoistureMap and RHM_MoistureMap.LAYER_COUNT) or 3
    local prevLayer = ((cur - 2) % count) + 1
    self:selectLayer(prevLayer)
end

function RHM_HarvestHistoryMoistureMap:onClickNextLayer()
    local cur = self.activeLayer or 1
    local count = (RHM_MoistureMap and RHM_MoistureMap.LAYER_COUNT) or 3
    local nextLayer = (cur % count) + 1
    self:selectLayer(nextLayer)
end

function RHM_HarvestHistoryMoistureMap:onClickToggleLayer()
    self:onClickNextLayer()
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

function RHM_HarvestHistoryMoistureMap:isAnyScanBusy()
    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    return (mapMgr ~= nil and (mapMgr.isBaking == true or mapMgr._visGenerating == true
        or mapMgr._fieldsPass1Job ~= nil or mapMgr._fieldsBorderJob ~= nil or mapMgr._fieldsVisGenerating == true))
        or (scanner ~= nil and scanner.isClientScanning ~= nil and scanner:isClientScanning() == true)
end

function RHM_HarvestHistoryMoistureMap:updateRefreshButtonState(isBusy)
    if self.btnRefresh == nil then
        return
    end
    local busy = (isBusy ~= nil) and (isBusy == true) or self:isAnyScanBusy()
    if self.btnRefresh.setDisabled ~= nil then
        self.btnRefresh:setDisabled(busy)
    end
    if busy then
        local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
        local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
        local pct = 0
        if scanner ~= nil and scanner.isClientScanning ~= nil and scanner:isClientScanning() then
            pct = math.floor((scanner:getClientScanProgress() or 0) * 100 + 0.5)
        elseif mapMgr ~= nil and mapMgr.isBaking then
            pct = math.floor((mapMgr:getBakeProgress() or 0) * 100 + 0.5)
        else
            pct = 99
        end
        local fmt = safeL10n("rhm_map_status_updating", "Updating... %d%%")
        self.btnRefresh:setText(string.format(fmt, pct))
    else
        self.btnRefresh:setText(safeL10n("rhm_map_btn_refresh", "Refresh"))
    end
end

function RHM_HarvestHistoryMoistureMap:selectLayer(layer)
    self.activeLayer = layer
    self._lastInspectKey = nil
    self._lastInspectTimeMs = 0
    self._lastMoistReadoutKey = nil
    self:refreshSidebarVisuals()
    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mapMgr ~= nil then
        mapMgr:ensureUpToDate(layer, false)
    end
    self:refreshStatusText()
    self:updateRefreshButtonState()
    self:refreshCursorReadout()
end

function RHM_HarvestHistoryMoistureMap:onClickRefreshMap()
    if self:isAnyScanBusy() then
        return
    end
    self._lastInspectKey = nil
    self._lastInspectTimeMs = 0
    self._lastMoistReadoutKey = nil
    local mapMgr = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mapMgr ~= nil then
        mapMgr:ensureUpToDate(self.activeLayer, true)
    end
    self:refreshStatusText()
    self:updateRefreshButtonState(true)
end
