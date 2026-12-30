-- ============================================================================
-- RH_HarvestHistoryFleet.lua
-- Realistic Harvesting Mod - Combine Fleet Telemetry Frame
-- ============================================================================

RH_HarvestHistoryFleet = {}
local HarvestHistoryFleet_mt = Class(RH_HarvestHistoryFleet, TabbedMenuFrameElement)

local safeL10n = RH_UIWidgets.tr

function RH_HarvestHistoryFleet.new(l18n)
    local self = TabbedMenuFrameElement.new(nil, HarvestHistoryFleet_mt)
    self.l18n = l18n
    self.fleetData = {}
    self.rawFleetData = {}
    self.fleetFilterMode = "active" -- "active" (default), "all", "sold"
    self.activeCombinesCount = 0
    self.soldCombinesCount = 0
    self.selectedIndex = 1
    return self
end

function RH_HarvestHistoryFleet:initialize()
end

function RH_HarvestHistoryFleet:onGuiSetupFinished()
    RH_HarvestHistoryFleet:superClass().onGuiSetupFinished(self)
    if self.fleetTable then
        self.fleetTable:setDataSource(self)
        self.fleetTable:setDelegate(self)
    end
end

function RH_HarvestHistoryFleet:onFrameOpen()
    RH_HarvestHistoryFleet:superClass().onFrameOpen(self)
    self._needsInitialAutoSelect = true
    self:updateData()
end

function RH_HarvestHistoryFleet:updateData()
    self:updateFilterUI()
    self:updateTables()
end

function RH_HarvestHistoryFleet:onFrameClose()
    RH_HarvestHistoryFleet:superClass().onFrameClose(self)
    self.refreshTimer = 0
end

function RH_HarvestHistoryFleet:update(dt)
    RH_HarvestHistoryFleet:superClass().update(self, dt)
    self.refreshTimer = (self.refreshTimer or 0) + dt
    if self.refreshTimer >= 1000 then
        self.refreshTimer = 0
        self:updateTables()
    end
end

function RH_HarvestHistoryFleet:updateFilterUI()
    local mode = self.fleetFilterMode or "active"
    if self.btnFilterActive and self.btnFilterActive.applyProfile then
        self.btnFilterActive:applyProfile(mode == "active" and "rhSubTabFilterActive" or "rhSubTabFilter")
        if self.btnFilterActive.setSelected then
            self.btnFilterActive:setSelected(mode == "active")
        end
    end
    if self.btnFilterAll and self.btnFilterAll.applyProfile then
        self.btnFilterAll:applyProfile(mode == "all" and "rhSubTabFilterActive" or "rhSubTabFilter")
        if self.btnFilterAll.setSelected then
            self.btnFilterAll:setSelected(mode == "all")
        end
    end
    if self.btnFilterSold and self.btnFilterSold.applyProfile then
        self.btnFilterSold:applyProfile(mode == "sold" and "rhSubTabFilterActive" or "rhSubTabFilter")
        if self.btnFilterSold.setSelected then
            self.btnFilterSold:setSelected(mode == "sold")
        end
    end
end

function RH_HarvestHistoryFleet:onClickFilterActive()
    if self.fleetFilterMode == "active" then return end
    self.fleetFilterMode = "active"
    self.selectedIndex = 1
    self:updateFilterUI()
    self:updateTables()
end

function RH_HarvestHistoryFleet:onClickFilterAll()
    if self.fleetFilterMode == "all" then return end
    self.fleetFilterMode = "all"
    self.selectedIndex = 1
    self:updateFilterUI()
    self:updateTables()
end

function RH_HarvestHistoryFleet:onClickFilterSold()
    if self.fleetFilterMode == "sold" then return end
    self.fleetFilterMode = "sold"
    self.selectedIndex = 1
    self:updateFilterUI()
    self:updateTables()
end

-- ============================================================================
-- FLEET TELEMETRY DATA COLLECTION
-- ============================================================================

function RH_HarvestHistoryFleet:updateSelectedCardData()
    local entry = self.fleetData[self.selectedIndex] or self.fleetData[1]
    if not entry then return end

    local sys = (RH_UnitConverter and RH_UnitConverter.getActiveSystem and RH_UnitConverter.getActiveSystem()) or 1
    local isLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss)

    -- Machine Switcher Header
    local titleStr = ""
    if entry.isEmpty then
        titleStr = entry.name
    elseif entry.isSold then
        local soldTag = (g_i18n and g_i18n:hasText("rh_field_sold") and g_i18n:getText("rh_field_sold")) or "[SOLD]"
        titleStr = string.format("[%d/%d]  %s  %s", self.selectedIndex, #self.fleetData, entry.name, soldTag)
    elseif entry.isMission then
        local badge = (g_i18n and g_i18n:hasText("rh_fleet_badge_mission") and g_i18n:getText("rh_fleet_badge_mission")) or "[Contract]"
        titleStr = string.format("[%d/%d]  %s  %s", self.selectedIndex, #self.fleetData, entry.name, badge)
    elseif entry.isLeased then
        local badge = (g_i18n and g_i18n:hasText("rh_fleet_badge_leased") and g_i18n:getText("rh_fleet_badge_leased")) or "[Leased]"
        titleStr = string.format("[%d/%d]  %s  %s", self.selectedIndex, #self.fleetData, entry.name, badge)
    else
        titleStr = string.format("[%d/%d]  %s", self.selectedIndex, #self.fleetData, entry.name)
    end
    if self.selectedCombineTitle then self.selectedCombineTitle:setText(titleStr) end

    -- Counter text on right of header band
    local countStr = ""
    local mode = self.fleetFilterMode or "active"
    if mode == "active" then
        local lbl = (g_i18n and g_i18n:hasText("rh_fleet_total_count_active") and g_i18n:getText("rh_fleet_total_count_active")) or "Active Harvesters"
        countStr = string.format("%s: %d", lbl, self.activeCombinesCount or #self.fleetData)
    elseif mode == "sold" then
        local lbl = (g_i18n and g_i18n:hasText("rh_fleet_total_count_sold") and g_i18n:getText("rh_fleet_total_count_sold")) or "Sold Harvesters"
        countStr = string.format("%s: %d", lbl, self.soldCombinesCount or #self.fleetData)
    else
        local lblAll = (g_i18n and g_i18n:hasText("rh_fleet_total_count") and g_i18n:getText("rh_fleet_total_count")) or "Total"
        local lblAct = (g_i18n and g_i18n:hasText("rh_filter_active") and g_i18n:getText("rh_filter_active")) or "Active"
        local lblSold = (g_i18n and g_i18n:hasText("rh_filter_sold") and g_i18n:getText("rh_filter_sold")) or "Sold"
        local totalCount = (self.activeCombinesCount or 0) + (self.soldCombinesCount or 0)
        countStr = string.format("%s: %d  (%s: %d | %s: %d)", lblAll, totalCount, lblAct, self.activeCombinesCount or 0, lblSold, self.soldCombinesCount or 0)
    end
    if self.fleetCountText then self.fleetCountText:setText(countStr) end

    -- CARD 1: Status & Field
    if self.card1FieldNumber then self.card1FieldNumber:setText(entry.field or "--") end
    if self.card1CropType then self.card1CropType:setText(entry.crop or "--") end
    if self.card1DriverText then self.card1DriverText:setText(entry.driver or "--") end
    if self.card1CutterWidth then
        if not entry.isSold and entry.cutterWidth and entry.cutterWidth > 0 then
            self.card1CutterWidth:setText(RH_UnitConverter.formatWidth(entry.cutterWidth, sys))
        else
            self.card1CutterWidth:setText("--")
        end
    end
    if self.card1GrainTank then
        if not entry.isSold and entry.capacity and entry.capacity > 0 then
            local cropSuffix = (entry.crop and entry.crop ~= "--") and (" " .. entry.crop) or ""
            self.card1GrainTank:setText(string.format("%.0f L (%.0f%%)%s", entry.fillLevel or 0, entry.tankPct or 0, cropSuffix))
        else
            self.card1GrainTank:setText("--")
        end
    end

    -- CARD 2: Performance & Harvest
    if self.card2SpeedText then
        if entry.isSold then
            self.card2SpeedText:setText("--")
        else
            self.card2SpeedText:setText(RH_UnitConverter.formatSpeed(entry.speed or 0, sys))
        end
    end
    if self.card2ThroughputText then
        if entry.isSold then
            self.card2ThroughputText:setText("--")
        else
            self.card2ThroughputText:setText(RH_UnitConverter.formatProductivity(entry.throughput or 0, sys, entry.fillTypeIndex))
        end
    end
    if self.card2HarvestedText then
        local harvTons
        if entry.harvestedMassKg and entry.harvestedMassKg > 0 then
            harvTons = entry.harvestedMassKg * 0.001
        else
            local densityKey = entry.fillTypeIndex or entry.rawCropName or entry.crop
            local density = (RH_UnitConverter and RH_UnitConverter.getCropDensityTonsPerLiter and RH_UnitConverter.getCropDensityTonsPerLiter(densityKey)) or 0.00075
            harvTons = (entry.totalHarvestedL or 0) * density
        end
        self.card2HarvestedText:setText(RH_UnitConverter.formatMass(harvTons, sys, entry.fillTypeIndex))
    end
    if self.card2YieldText then
        if not entry.isSold and entry.currentYield and entry.currentYield > 0.01 then
            self.card2YieldText:setText(RH_UnitConverter.formatYield(entry.currentYield, sys, entry.fillTypeIndex))
        elseif not entry.isSold and entry.lastYield and entry.lastYield > 0.01 then
            self.card2YieldText:setText(RH_UnitConverter.formatYield(entry.lastYield, sys, entry.fillTypeIndex))
        elseif not entry.isSold and entry.avgYield and entry.avgYield > 0.01 then
            self.card2YieldText:setText(RH_UnitConverter.formatYield(entry.avgYield, sys, entry.fillTypeIndex))
        else
            self.card2YieldText:setText("--")
        end
    end
    if self.card2OperatingHours then
        local wSec = entry.workSeconds or ((entry.hours or 0) * 3600.0)
        if wSec < 3600 then
            local mins = math.floor(wSec / 60.0)
            local secs = math.floor(wSec % 60)
            self.card2OperatingHours:setText(string.format("%d min %02d s", mins, secs))
        else
            self.card2OperatingHours:setText(string.format("%.1f h", wSec / 3600.0))
        end
    end

    -- CARD 3: Load & Losses
    if self.card3EngineLoad then
        if entry.isSold then
            self.card3EngineLoad:setText("--")
            RH_UIColors.applyTextColor(self.card3EngineLoad, RH_UIColors.GRAY)
        else
            self.card3EngineLoad:setText(string.format("%.0f%%", (entry.engineLoad or 0) * 100.0))
            RH_UIColors.applyTextColor(self.card3EngineLoad, RH_UIColors.getLoadColor(entry.engineLoad))
        end
    end
    if self.card3LossPct then
        if isLossEnabled then
            local lp = entry.cropLoss or 0
            self.card3LossPct:setText(string.format("%.2f%%", lp))
            RH_UIColors.applyTextColor(self.card3LossPct, RH_UIColors.getLossColor(lp))
        else
            self.card3LossPct:setText("OFF")
            RH_UIColors.applyTextColor(self.card3LossPct, RH_UIColors.GRAY)
        end
    end
    if self.card3LossVolume then
        if isLossEnabled then
            local density = (RH_UnitConverter and RH_UnitConverter.getCropDensityTonsPerLiter and RH_UnitConverter.getCropDensityTonsPerLiter(entry.crop or entry.fillTypeIndex)) or 0.00075
            local lostTons = (entry.totalLostL or 0) * density
            self.card3LossVolume:setText(RH_UnitConverter.formatMass(lostTons, sys))
            RH_UIColors.applyTextColor(self.card3LossVolume, RH_UIColors.getLossColor(entry.cropLoss))
        else
            self.card3LossVolume:setText("--")
            RH_UIColors.applyTextColor(self.card3LossVolume, RH_UIColors.GRAY)
        end
    end
    if self.card3RankText then
        local rank = isLossEnabled and (entry.rank or "A") or "A"
        self.card3RankText:setText(string.format("[%s]", rank))
        RH_UIColors.applyTextColor(self.card3RankText, RH_UIColors.getRankColor(rank))
    end
    if self.card3WearText then
        if entry.isSold then
            self.card3WearText:setText("--")
            RH_UIColors.applyTextColor(self.card3WearText, RH_UIColors.GRAY)
        else
            local dmg = entry.damage or 0
            self.card3WearText:setText(string.format("%.0f%%", dmg * 100.0))
            RH_UIColors.applyTextColor(self.card3WearText, RH_UIColors.getWearColor(dmg))
        end
    end
end

function RH_HarvestHistoryFleet:onClickPrevCombine()
    if #self.fleetData <= 1 then return end
    self.selectedIndex = self.selectedIndex - 1
    if self.selectedIndex < 1 then
        self.selectedIndex = #self.fleetData
    end
    self:updateSelectedCardData()
    if self.fleetTable and self.fleetTable.setSelectedIndex then
        self.fleetTable:setSelectedIndex(self.selectedIndex)
    end
end

function RH_HarvestHistoryFleet:onClickNextCombine()
    if #self.fleetData <= 1 then return end
    self.selectedIndex = self.selectedIndex + 1
    if self.selectedIndex > #self.fleetData then
        self.selectedIndex = 1
    end
    self:updateSelectedCardData()
    if self.fleetTable and self.fleetTable.setSelectedIndex then
        self.fleetTable:setSelectedIndex(self.selectedIndex)
    end
end

-- ============================================================================
-- SEASON HISTORY DATA COLLECTION & 3-CARD DASHBOARD
-- ============================================================================

function RH_HarvestHistoryFleet:getNumberOfSections()
    return 1
end

function RH_HarvestHistoryFleet:getNumberOfItemsInSection(list, section)
    return #self.fleetData
end

function RH_HarvestHistoryFleet:getTitleForSectionHeader(list, section)
    return ""
end

function RH_HarvestHistoryFleet:populateCellForItemInSection(list, section, index, cell)
    if list == self.historyTable then
        local entry = self.historyData[index]
        if not entry then return end

        local yElem = cell:getDescendantByName("histYear")
        if yElem and yElem.setText then yElem:setText(entry.year) end

        local fElem = cell:getDescendantByName("histField")
        if fElem and fElem.setText then fElem:setText(entry.field) end

        local cElem = cell:getDescendantByName("histCrop")
        if cElem and cElem.setText then cElem:setText(entry.crop) end

        local aElem = cell:getDescendantByName("histArea")
        if aElem and aElem.setText then aElem:setText(entry.area) end

        local hElem = cell:getDescendantByName("histHarvested")
        if hElem and hElem.setText then hElem:setText(entry.harvested) end

        local ydElem = cell:getDescendantByName("histYield")
        if ydElem and ydElem.setText then ydElem:setText(entry.yield) end

        local lElem = cell:getDescendantByName("histLoss")
        if lElem and lElem.setText then
            lElem:setText(entry.loss)
            if entry.lossPct ~= nil then
                RH_UIColors.applyTextColor(lElem, RH_UIColors.getLossColor(entry.lossPct))
            else
                RH_UIColors.applyTextColor(lElem, RH_UIColors.GRAY)
            end
        end

        local mElem = cell:getDescendantByName("histMoney")
        if mElem and mElem.setText then
            mElem:setText(entry.money)
            if entry.lossMoney and entry.lossMoney > 0 then
                RH_UIColors.applyTextColor(mElem, RH_UIColors.RED)
            else
                RH_UIColors.applyTextColor(mElem, RH_UIColors.WHITE)
            end
        end
        return
    end

    -- Fleet Table Population
    local entry = self.fleetData[index]
    if not entry then return end

    local nameElem = cell:getDescendantByName("machineName")
    if nameElem and nameElem.setText then
        local displayName = entry.name
        if entry.isMission then
            local badge = (g_i18n and g_i18n:hasText("rh_fleet_badge_mission") and g_i18n:getText("rh_fleet_badge_mission")) or "[Contract]"
            displayName = string.format("%s %s", entry.name, badge)
        elseif entry.isLeased then
            local badge = (g_i18n and g_i18n:hasText("rh_fleet_badge_leased") and g_i18n:getText("rh_fleet_badge_leased")) or "[Leased]"
            displayName = string.format("%s %s", entry.name, badge)
        end
        nameElem:setText(displayName)
    end

    local fieldElem = cell:getDescendantByName("fieldStr")
    if fieldElem and fieldElem.setText then fieldElem:setText(entry.field or "--") end

    local statElem = cell:getDescendantByName("statusStr")
    if statElem and statElem.setText then
        statElem:setText(entry.status or "--")
        RH_UIColors.applyTextColor(statElem, RH_UIColors.getStatusColor(entry.statusCode))
    end

    local sys = (RH_UnitConverter and RH_UnitConverter.getActiveSystem and RH_UnitConverter.getActiveSystem()) or 1
    local isLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss)

    local speedElem = cell:getDescendantByName("speedStr")
    if speedElem and speedElem.setText then
        if entry.isSold then
            speedElem:setText("--")
        else
            speedElem:setText(RH_UnitConverter.formatSpeed(entry.speed or 0, sys))
        end
    end

    local loadElem = cell:getDescendantByName("loadStr")
    if loadElem and loadElem.setText then
        if entry.isSold then
            loadElem:setText("--")
            RH_UIColors.applyTextColor(loadElem, RH_UIColors.GRAY)
        else
            loadElem:setText(string.format("%.0f%%", (entry.engineLoad or 0) * 100.0))
            RH_UIColors.applyTextColor(loadElem, RH_UIColors.getLoadColor(entry.engineLoad))
        end
    end

    local lossElem = cell:getDescendantByName("lossStr")
    if lossElem and lossElem.setText then
        if isLossEnabled then
            local lp = entry.cropLoss or 0
            lossElem:setText(string.format("%.2f%%", lp))
            RH_UIColors.applyTextColor(lossElem, RH_UIColors.getLossColor(lp))
        else
            lossElem:setText("OFF")
            RH_UIColors.applyTextColor(lossElem, RH_UIColors.GRAY)
        end
    end

    local tankElem = cell:getDescendantByName("tankStr")
    if tankElem and tankElem.setText then
        if not entry.isSold and entry.capacity and entry.capacity > 0 then
            local cropSuffix = (entry.fillLevel and entry.fillLevel > 0 and entry.crop and entry.crop ~= "--") and (" " .. entry.crop) or ""
            tankElem:setText(string.format("%.0f L (%.0f%%)%s", entry.fillLevel or 0, entry.tankPct or 0, cropSuffix))
        else
            tankElem:setText("--")
        end
    end
end

function RH_HarvestHistoryFleet:onClickListItem(list, section, index)
    if list == self.fleetTable and index and index >= 1 and index <= #self.fleetData then
        self.selectedIndex = index
        self:updateSelectedCardData()
    end
end

function RH_HarvestHistoryFleet:onListSelectionChanged(list, section, index)
    if list == self.fleetTable and index and index >= 1 and index <= #self.fleetData then
        self.selectedIndex = index
        self:updateSelectedCardData()
    end
end
