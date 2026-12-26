-- EN: In-place Field Dossier drill-down view, crop cluster pills, and operations log for RHM_HarvestHistoryFields.
-- UA: Вбудоване досьє поля, перемикання культур кластера та журнал операцій для RHM_HarvestHistoryFields.

local COLOR_PROFIT  = RHM_UIColors.GREEN
local COLOR_WARN    = RHM_UIColors.ORANGE
local COLOR_NEUTRAL = RHM_UIColors.WHITE
local COLOR_DIM     = RHM_UIColors.GRAY
local COLOR_YELLOW  = RHM_UIColors.YELLOW
local COLOR_CYAN    = RHM_UIColors.CYAN

local FALLBACK_STRAW_CROPS = {
    WHEAT = true,
    BARLEY = true,
    OAT = true,
    RYE = true,
    TRITICALE = true,
    SPELT = true,
}

local safeL10n = RH_UIWidgets.tr
local formatMoneySigned = RHM_UnitConverter.formatMoneySigned
local formatDurationStr = RHM_UnitConverter.formatDurationStr

local function applyPillStyle(btn, active, activeProf, inactiveProf, labelText)
    if not btn then return end
    if labelText and btn.setText then
        btn:setText(labelText)
    end
    local w = btn.size and btn.size[1] or nil
    local h = btn.size and btn.size[2] or nil
    if btn.applyProfile then
        btn:applyProfile(active and activeProf or inactiveProf)
    end
    if w and h and btn.setSize then
        btn:setSize(w, h)
    end
    if btn.setSelected then
        btn:setSelected(active)
    end
end

local formatCropDisplayName = RHM_HarvestHistoryFields._formatCropDisplayName
local resolveCropPricePerLiter = RHM_HarvestHistoryFields._resolveCropPricePerLiter
local resolveCropDensity = RHM_HarvestHistoryFields._resolveCropDensity
local isStrawRecordCrop = RHM_HarvestHistoryFields._isStrawRecordCrop
local isStrawProducingCrop = RHM_HarvestHistoryFields._isStrawProducingCrop
local buildFieldBaseLabel = RHM_HarvestHistoryFields._buildFieldBaseLabel
local buildTypeBadge = RHM_HarvestHistoryFields._buildTypeBadge
local buildCombineDisplayNames = RHM_HarvestHistoryFields._buildCombineDisplayNames

function RHM_HarvestHistoryFields:isDetailOpen()
    return self.isDetailMode == true
end

function RHM_HarvestHistoryFields:applyViewVisibility()
    if self.fieldsListPanel and self.fieldsListPanel.setVisible then
        self.fieldsListPanel:setVisible(not self.isDetailMode)
    end
    if self.fieldDetailPanel and self.fieldDetailPanel.setVisible then
        self.fieldDetailPanel:setVisible(self.isDetailMode)
    end
    local histGui = g_realisticHarvestManager and g_realisticHarvestManager.historyGUI
    if histGui and histGui.updateMenuButtonsForPage then
        histGui:updateMenuButtonsForPage(self)
    end
end

function RHM_HarvestHistoryFields:closeDetail()
    if not self.isDetailMode then
        return
    end
    self.isDetailMode = false
    self:applyViewVisibility()
    if self.fieldsTable and self.fieldsTable.setSelectedIndex and #self.fieldsData > 0 then
        local idx = math.min(self.selectedIndex or 1, #self.fieldsData)
        self.fieldsTable:setSelectedIndex(idx)
    end
end







function RHM_HarvestHistoryFields:updateOpenDetailsButtonState()
    if self.btnOpenDetails and self.btnOpenDetails.setDisabled then
        local entry = self.fieldsData[self.selectedIndex]
        local canOpen = (entry ~= nil) and (not entry.isEmpty)
        self.btnOpenDetails:setDisabled(not canOpen)
    end
end


function RHM_HarvestHistoryFields:openDetailForItem(item, preserveScope)
    if not item or item.isEmpty then
        return
    end
    local prevCropRaw = preserveScope and self.detailClusterCrops and self.detailClusterCrops[self.detailActiveCropIdx]
        and self.detailClusterCrops[self.detailActiveCropIdx].rawCrop or nil
    local wasAllScope = preserveScope and (self.detailActiveCropIdx == 0)

    self.detailFieldRow = item
    self.detailFieldId = item.fieldId
    self.detailIsContract = item.isContract
    self.detailFieldLabel = item.field
    self.detailClusterCrops = item.cropItems or { item }

    if #self.detailClusterCrops > 1 then
        if wasAllScope or not preserveScope then
            self.detailActiveCropIdx = 0
        else
            self.detailActiveCropIdx = 0
            if prevCropRaw then
                for i, c in ipairs(self.detailClusterCrops) do
                    if c.rawCrop == prevCropRaw then
                        self.detailActiveCropIdx = i
                        break
                    end
                end
            end
        end
    else
        self.detailActiveCropIdx = 1
    end

    if not preserveScope then
        self.detailOpsFilterMode = "all"
    end

    self.isDetailMode = true
    self:applyViewVisibility()
    self:populateDetailView()
end

function RHM_HarvestHistoryFields:populateEmptySeasonDetail(sys, isLossEnabled)
    local placeholder = {
        fieldId = self.detailFieldId or 0,
        field = self.detailFieldLabel or buildFieldBaseLabel(self.detailFieldId or 0, (self.detailFieldId or 0) < 0),
        typeLabel = select(1, buildTypeBadge(self.detailIsContract == true, false)),
        typeColor = select(2, buildTypeBadge(self.detailIsContract == true, false)),
        status = safeL10n("rhm_fields_no_season_data", "No data in this season"),
        statusCode = "BARE",
        crop = safeL10n("rhm_fields_no_season_data", "No data in this season"),
        cropCellText = safeL10n("rhm_fields_no_season_data", "No data in this season"),
        nominalAreaHa = 0,
        realFieldAreaHa = 0,
        progressPct = 0,
        harvestedAreaHa = 0,
        harvestedLiters = 0,
        harvestedTons = 0,
        yield = "--",
        lostTons = 0,
        lossPct = 0,
        loss = isLossEnabled and "--" or "OFF",
        cropNetMargin = 0,
        strawNetMargin = 0,
        rawMoney = 0,
        money = "$0",
        rank = "A",
        rankDisplay = "--",
        sessionDuration = 0,
        fuelUsedL = 0,
        strawStateKey = "none",
        strawProgressPct = 0,
        hasStrawData = false,
        reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
        opsLog = {},
    }
    self.detailFieldRow = placeholder
    self.detailClusterCrops = { placeholder }
    self.detailActiveCropIdx = 1
    self:populateDetailView()
end


function RHM_HarvestHistoryFields:selectDetailCrop(idx)
    if not self.detailClusterCrops then
        return
    end
    if idx == 0 and #self.detailClusterCrops > 1 then
        self.detailActiveCropIdx = 0
        self:populateDetailView()
        return
    end
    if idx >= 1 and idx <= #self.detailClusterCrops then
        self.detailActiveCropIdx = idx
        self:populateDetailView()
    end
end

local function setBarWidthAndColor(fillElem, bgElem, ratio, color)
    if not fillElem or not bgElem or not bgElem.size then
        return
    end
    local clamped = math.max(0, math.min(1, ratio or 0))
    if clamped <= 0.001 then
        if fillElem.setVisible then
            fillElem:setVisible(false)
        end
        return
    end
    if fillElem.setVisible then
        fillElem:setVisible(true)
    end
    local bgW = bgElem.size[1] or (400 / 1920)
    fillElem:setSize(math.max(0.003, clamped * bgW), nil)
    if color and fillElem.setImageColor then
        fillElem:setImageColor(nil, color[1], color[2], color[3], color[4] or 1.0)
    end
end

function RHM_HarvestHistoryFields:populateDetailView()
    local crops = self.detailClusterCrops or {}
    local item
    if self.detailActiveCropIdx == 0 and #crops > 1 and self.detailFieldRow then
        item = self.detailFieldRow
    else
        item = crops[self.detailActiveCropIdx] or crops[1] or self.detailFieldRow
    end
    if not item then return end

    local sys = (RHM_UnitConverter and RHM_UnitConverter.getActiveSystem and RHM_UnitConverter.getActiveSystem()) or 1
    local isLossEnabled = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableCropLoss)

    -- Header Band
    if self.detailTitleText then
        self.detailTitleText:setText(string.format("%s  —  %s", item.field or "--", item.crop or "--"))
    end
    if self.detailTypeBadge then
        self.detailTypeBadge:setText(item.typeLabel or "--")
        RHM_UIColors.applyTextColor(self.detailTypeBadge, item.typeColor or COLOR_NEUTRAL)
    end
    if self.detailStatusBadge then
        self.detailStatusBadge:setText(item.status or "--")
        RHM_UIColors.applyTextColor(self.detailStatusBadge, RHM_UIColors.getStatusColor(item.statusCode))
    end
    if self.detailAreaBadge then
        local totalArea = (item.realFieldAreaHa and item.realFieldAreaHa > 0) and item.realFieldAreaHa or (item.nominalAreaHa or 0)
        self.detailAreaBadge:setText(RHM_UnitConverter.formatArea(totalArea, sys))
    end
    if self.detailSeasonText then
        self.detailSeasonText:setText(self.currentTitleStr or "--")
    end

    -- Multi-Crop Switcher Bar (All Crops + per-crop tabs)
    local cropBtns = { self.btnDetailCrop1, self.btnDetailCrop2, self.btnDetailCrop3, self.btnDetailCrop4 }
    local numCrops = #crops
    if numCrops > 1 then
        if self.detailSingleCropInfo and self.detailSingleCropInfo.setVisible then
            self.detailSingleCropInfo:setVisible(false)
        end
        if self.btnDetailAllCrops then
            if self.btnDetailAllCrops.setVisible then self.btnDetailAllCrops:setVisible(true) end
            applyPillStyle(self.btnDetailAllCrops, self.detailActiveCropIdx == 0, "rhmPillFilterActive", "rhmPillFilter",
                string.format("%s (%s)", safeL10n("rhm_fields_all_crops", "All Crops"), (self.detailFieldRow and self.detailFieldRow.area) or item.area or "--"))
        end
        for i, btn in ipairs(cropBtns) do
            if btn then
                local cItem = crops[i]
                if cItem then
                    if btn.setVisible then btn:setVisible(true) end
                    applyPillStyle(btn, i == self.detailActiveCropIdx, "rhmPillFilterActive", "rhmPillFilter",
                        string.format("%s (%s)", cItem.crop or "--", cItem.area or "--"))
                elseif btn.setVisible then
                    btn:setVisible(false)
                end
            end
        end
    else
        if self.btnDetailAllCrops and self.btnDetailAllCrops.setVisible then
            self.btnDetailAllCrops:setVisible(false)
        end
        for _, btn in ipairs(cropBtns) do
            if btn and btn.setVisible then btn:setVisible(false) end
        end
        if self.detailSingleCropInfo then
            if self.detailSingleCropInfo.setVisible then self.detailSingleCropInfo:setVisible(true) end
            self.detailSingleCropInfo:setText(string.format("%s  |  %s", item.cropCellText or item.crop or "--", item.status or "--"))
        end
    end

    -- ROW 1 CARD A: Main Harvest
    local nomHa = (item.rawCrop == "ALL" and item.realFieldAreaHa and item.realFieldAreaHa > 0.01)
        and item.realFieldAreaHa
        or ((item.nominalAreaHa and item.nominalAreaHa > 0.01) and item.nominalAreaHa or (item.harvestedAreaHa or 0))
    local harvHa = item.harvestedAreaHa or 0
    local covPct = math.max(0, math.min(100.0, item.progressPct or 0))
    if self.detailHarvCardTitle then
        self.detailHarvCardTitle:setText(string.format("%s  —  %s", safeL10n("rhm_card_field_yield", "PRODUCTION"), item.crop or "--"))
    end
    if self.detailHarvAreaVal then
        self.detailHarvAreaVal:setText(string.format("%s / %s",
            RHM_UnitConverter.formatArea(harvHa, sys), RHM_UnitConverter.formatArea(nomHa, sys)))
    end
    if self.detailHarvProgressVal then
        self.detailHarvProgressVal:setText(string.format("%.1f%%", covPct))
        RHM_UIColors.applyTextColor(self.detailHarvProgressVal, RHM_UIColors.getStatusColor(item.statusCode))
    end
    setBarWidthAndColor(self.detailHarvBarFill, self.detailHarvBarBg, covPct / 100.0, RHM_UIColors.getStatusColor(item.statusCode))
    if self.detailHarvMassVal then
        self.detailHarvMassVal:setText((item.harvestedTons and item.harvestedTons > 0) and RHM_UnitConverter.formatMass(item.harvestedTons, sys) or "--")
    end
    if self.detailHarvLitersVal then
        self.detailHarvLitersVal:setText((item.harvestedLiters and item.harvestedLiters > 0) and string.format("%.0f L", item.harvestedLiters) or "--")
    end
    if self.detailHarvYieldVal then
        self.detailHarvYieldVal:setText(item.yield or "--")
    end
    if self.detailHarvQualityVal then
        local rhmSettings = g_realisticHarvestManager and g_realisticHarvestManager.settings
        local qMode = (rhmSettings and rhmSettings.grainQualityMode) or 3
        local qVol = item.qualityVolL or 0
        if qMode <= 1 or qVol <= 0.1 then
            self.detailHarvQualityVal:setText("--")
            RHM_UIColors.applyTextColor(self.detailHarvQualityVal, COLOR_DIM)
        else
            local avgImp = (item.qualityImpSum or 0) / qVol
            local avgCrk = (item.qualityCrkSum or 0) / qVol
            local avgWetEx = (item.qualityWetExSum or 0) / qVol
            local grade = 2
            if RHM_CombineMemory and RHM_CombineMemory.computeCropQualityGrade then
                local ignoreMoist = (avgWetEx <= 0.001)
                grade = RHM_CombineMemory.computeCropQualityGrade(avgImp, avgCrk, 14.5 + avgWetEx, 14.5, ignoreMoist)
            end
            local clsLbl = safeL10n("rhm_quality_class_" .. tostring(grade), "Class " .. tostring(grade))
            self.detailHarvQualityVal:setText(string.format("%s · %.1f%% / %.1f%%", clsLbl, avgImp, avgCrk))
            local qCol = RHM_UIColors.WHITE
            if grade == 1 then qCol = COLOR_PROFIT
            elseif grade == 3 then qCol = COLOR_YELLOW
            elseif grade == 4 then qCol = COLOR_WARN
            end
            RHM_UIColors.applyTextColor(self.detailHarvQualityVal, qCol)
        end
    end
    if self.detailHarvDurVal then
        self.detailHarvDurVal:setText(formatDurationStr(item.sessionDuration))
    end
    if self.detailHarvFuelVal then
        self.detailHarvFuelVal:setText(((item.fuelUsedL or 0) > 0) and string.format("%.1f L", item.fuelUsedL) or "--")
    end

    -- ROW 1 CARD B: Straw & Byproducts
    local sStateKey = item.strawStateKey or "none"
    local sLblKey = "rhm_fields_straw_state_" .. sStateKey
    local sStatusTxt = safeL10n(sLblKey, sStateKey)
    local sCol = COLOR_DIM
    if sStateKey == "collected" then
        sCol = COLOR_PROFIT
    elseif sStateKey == "collecting" then
        sCol = COLOR_YELLOW
    elseif sStateKey == "not_collected" then
        sCol = COLOR_WARN
    elseif sStateKey == "expected" then
        sCol = COLOR_CYAN
    end
    if self.detailStrawStatusVal then
        self.detailStrawStatusVal:setText(sStatusTxt)
        RHM_UIColors.applyTextColor(self.detailStrawStatusVal, sCol)
    end
    if self.detailStrawRevVal then
        local rev = item.strawNetMargin or 0
        self.detailStrawRevVal:setText(item.hasStrawData and formatMoneySigned(rev) or "--")
        RHM_UIColors.applyTextColor(self.detailStrawRevVal, item.hasStrawData and RHM_UIColors.getMoneyColor(rev) or COLOR_DIM)
    end
    setBarWidthAndColor(self.detailStrawBarFill, self.detailStrawBarBg, (item.strawProgressPct or 0) / 100.0, sCol)
    if self.detailStrawMassVal then
        self.detailStrawMassVal:setText((item.hasStrawData and (item.strawMassT or 0) > 0) and RHM_UnitConverter.formatMass(item.strawMassT, sys) or "--")
    end
    if self.detailStrawLitersVal then
        self.detailStrawLitersVal:setText((item.hasStrawData and (item.strawLiters or 0) > 0) and string.format("%.0f L", item.strawLiters) or "--")
    end
    if self.detailStrawAreaVal then
        self.detailStrawAreaVal:setText((item.hasStrawData and (item.strawAreaHa or 0) > 0) and RHM_UnitConverter.formatArea(item.strawAreaHa, sys) or "--")
    end
    if self.detailStrawLossVal then
        if item.hasStrawData and isLossEnabled then
            self.detailStrawLossVal:setText(string.format("%.2f%%", item.strawLossPct or 0))
            RHM_UIColors.applyTextColor(self.detailStrawLossVal, RHM_UIColors.getLossColor(item.strawLossPct))
        else
            self.detailStrawLossVal:setText("--")
            RHM_UIColors.applyTextColor(self.detailStrawLossVal, COLOR_DIM)
        end
    end
    if self.detailStrawOpsVal then
        self.detailStrawOpsVal:setText(item.hasStrawData and tostring(item.strawOpsCount or 1) or "0")
    end

    -- ROW 1 CARD C: Losses & Economics
    if self.detailLossRateVal then
        if isLossEnabled then
            self.detailLossRateVal:setText(item.loss or "0.00%")
            RHM_UIColors.applyTextColor(self.detailLossRateVal, RHM_UIColors.getLossColor(item.lossPct))
        else
            self.detailLossRateVal:setText("OFF")
            RHM_UIColors.applyTextColor(self.detailLossRateVal, COLOR_DIM)
        end
    end
    if self.detailLossMassSub then
        self.detailLossMassSub:setText(isLossEnabled and RHM_UnitConverter.formatMass(item.lostTons or 0, sys) or "--")
    end
    if self.detailNetMarginVal then
        self.detailNetMarginVal:setText(item.money or "$0")
        RHM_UIColors.applyTextColor(self.detailNetMarginVal, RHM_UIColors.getMoneyColor(item.rawMoney))
    end
    if self.detailMarginSplitSub then
        self.detailMarginSplitSub:setText(string.format(
            safeL10n("rhm_fields_margin_split", "Crop: %s  |  Straw: %s"),
            formatMoneySigned(item.cropNetMargin or 0), formatMoneySigned(item.strawNetMargin or 0)))
    end
    if self.detailRankVal then
        self.detailRankVal:setText(item.rankDisplay or "[A]")
        RHM_UIColors.applyTextColor(self.detailRankVal, RHM_UIColors.getRankColor(item.rank))
    end

    local r = item.reasons or {}
    local sp = isLossEnabled and (r.speed or 0) or 0
    local st = isLossEnabled and (r.settings or 0) or 0
    local mo = isLossEnabled and (r.moisture or 0) or 0
    local wr = isLossEnabled and (r.wear or 0) or 0
    local sl = isLossEnabled and (r.slope or 0) or 0
    local rTotal = sp + st + mo + wr + sl
    local function setCause(bgElem, fillElem, pctElem, val)
        local pct = (rTotal > 0.001) and ((val / rTotal) * 100.0) or 0
        if pctElem then pctElem:setText(string.format("%.0f%%", pct)) end
        local barRatio = (pct >= 0.5) and (pct / 100.0) or 0
        local barColor = (pct >= 0.5) and RHM_UIColors.getLossColor(pct * 0.04) or COLOR_DIM
        setBarWidthAndColor(fillElem, bgElem, barRatio, barColor)
    end
    setCause(self.detailCauseSpeedBg, self.detailCauseSpeedFill, self.detailCauseSpeedPct, sp)
    setCause(self.detailCauseSettingsBg, self.detailCauseSettingsFill, self.detailCauseSettingsPct, st)
    setCause(self.detailCauseMoistureBg, self.detailCauseMoistureFill, self.detailCauseMoisturePct, mo)
    setCause(self.detailCauseWearBg, self.detailCauseWearFill, self.detailCauseWearPct, wr)
    setCause(self.detailCauseSlopeBg, self.detailCauseSlopeFill, self.detailCauseSlopePct, sl)

    -- ROW 2 LEFT: Field / Cluster Composition
    local mems = item.clusterMembers
    if self.detailCompTypeVal then
        if item.isCustom then
            self.detailCompTypeVal:setText(safeL10n("rhm_fields_comp_custom", "Player-Plowed Plot"))
        elseif mems and #mems > 1 then
            self.detailCompTypeVal:setText(string.format(safeL10n("rhm_fields_comp_merged", "Merged Cluster (%d fields)"), #mems))
        else
            self.detailCompTypeVal:setText(safeL10n("rhm_fields_comp_single", "Single Parcel"))
        end
    end
    if self.detailCompMembersVal then
        if item.isCustom then
            self.detailCompMembersVal:setText(item.field or "--")
        elseif mems and #mems > 1 then
            local parts = {}
            for _, mId in ipairs(mems) do
                table.insert(parts, "#" .. tostring(mId))
            end
            self.detailCompMembersVal:setText(table.concat(parts, ", "))
        else
            self.detailCompMembersVal:setText("#" .. tostring(item.fieldId or 0))
        end
    end
    if self.detailCompAreaVal then
        local rArea = (item.realFieldAreaHa and item.realFieldAreaHa > 0) and item.realFieldAreaHa or (item.nominalAreaHa or 0)
        self.detailCompAreaVal:setText(RHM_UnitConverter.formatArea(rArea, sys))
    end
    if self.detailCompOwnerVal then
        self.detailCompOwnerVal:setText(item.typeLabel or "--")
        RHM_UIColors.applyTextColor(self.detailCompOwnerVal, item.typeColor or COLOR_NEUTRAL)
    end

    -- ROW 2 RIGHT: Operations Log with In-Dossier Type Filter
    local opsMode = self.detailOpsFilterMode or "all"
    applyPillStyle(self.btnOpsFilterAll, opsMode == "all", "rhmPillSmallActive", "rhmPillSmall")
    applyPillStyle(self.btnOpsFilterHarvest, opsMode == "harvest", "rhmPillSmallActive", "rhmPillSmall")
    applyPillStyle(self.btnOpsFilterStraw, opsMode == "straw", "rhmPillSmallActive", "rhmPillSmall")

    -- Deduplicate & merge repeated passes of the same combine per field+crop,
    -- stripping AI helper suffixes and hiding redundant unnamed archives when named passes exist.
    local compactOps = {}
    local groupedOps = {}
    local bucketHasNamed = {}
    local curTracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local curFarm = curTracker and curTracker.getFarmData and curTracker:getFarmData(self.activeFarmId or 1)
    local combineDisplayNames = curFarm and buildCombineDisplayNames(curFarm) or {}

    for _, op in ipairs(item.opsLog or {}) do
        if op.isLive or op.hasMachineName then
            local cUp = string.upper(tostring(op.cropName or op.cropDisplay or "--"))
            bucketHasNamed[string.format("%s_%s", (op.isStraw == true) and "S" or "H", cUp)] = true
        end
    end

    for _, op in ipairs(item.opsLog or {}) do
        local isStrawOp = (op.isStraw == true)
        local cUp = string.upper(tostring(op.cropName or op.cropDisplay or "--"))
        local bKey = string.format("%s_%s", isStrawOp and "S" or "H", cUp)
        local isNamed = (op.isLive or op.hasMachineName)
        if isNamed or not bucketHasNamed[bKey] then
            local mKey = op.machineKey
            local rawMachine = op.machine or "--"
            local cleanMachine = (RHM_HarvestTracker and RHM_HarvestTracker.stripHelperSuffix)
                and RHM_HarvestTracker.stripHelperSuffix(rawMachine) or rawMachine
            local displayMachine = (mKey and mKey ~= "" and combineDisplayNames[mKey]) or cleanMachine
            local gKey
            if isNamed then
                if mKey and mKey ~= "" then
                    gKey = string.format("%s_MK_%s", bKey, tostring(mKey))
                else
                    gKey = string.format("%s_NM_%s", bKey, string.upper(tostring(cleanMachine)))
                end
            else
                gKey = string.format("%s_AR", bKey)
            end

            local ex = groupedOps[gKey]
            if not ex then
                ex = {
                    isStraw = isStrawOp,
                    isLive = op.isLive == true,
                    hasMachineName = isNamed,
                    machineKey = mKey or "",
                    cropName = op.cropName,
                    cropDisplay = op.cropDisplay,
                    typeLabel = op.typeLabel,
                    machine = displayMachine,
                    areaHa = op.areaHa or 0,
                    harvL = op.harvL or 0,
                    harvT = op.harvT or 0,
                    lostL = op.lostL or 0,
                    bioVol = op.bioVol or ((op.harvL or 0) + (op.lostL or 0)),
                    rank = op.rank or "A",
                }
                groupedOps[gKey] = ex
                table.insert(compactOps, ex)
            else
                ex.isLive = ex.isLive or (op.isLive == true)
                ex.areaHa = ex.areaHa + (op.areaHa or 0)
                ex.harvL = ex.harvL + (op.harvL or 0)
                ex.harvT = ex.harvT + (op.harvT or 0)
                ex.lostL = ex.lostL + (op.lostL or 0)
                ex.bioVol = ex.bioVol + (op.bioVol or ((op.harvL or 0) + (op.lostL or 0)))
                local lp = (isLossEnabled and ex.bioVol > 0) and ((ex.lostL / ex.bioVol) * 100.0) or 0
                ex.rank = isLossEnabled and RHM_HarvestTracker.calculateEfficiencyRank(lp) or "A"
            end
        end
    end

    table.sort(compactOps, function(a, b)
        local la = a.isLive and 1 or (a.hasMachineName and 2 or 3)
        local lb = b.isLive and 1 or (b.hasMachineName and 2 or 3)
        if la ~= lb then
            return la < lb
        end
        if math.abs((a.harvL or 0) - (b.harvL or 0)) > 1 then
            return (a.harvL or 0) > (b.harvL or 0)
        end
        return (a.areaHa or 0) > (b.areaHa or 0)
    end)

    self.detailOpsData = {}
    for _, op in ipairs(compactOps) do
        local isStrawOp = (op.isStraw == true)
        local matchOps = (opsMode == "all") or (opsMode == "straw" and isStrawOp) or (opsMode == "harvest" and not isStrawOp)
        if matchOps then
            local bio = op.bioVol or ((op.harvL or 0) + (op.lostL or 0))
            local lPct = (isLossEnabled and bio > 0) and (((op.lostL or 0) / bio) * 100.0) or 0
            local typeLbl = op.typeLabel or "--"
            if op.cropDisplay and op.cropDisplay ~= "--" and #crops > 1 and not isStrawOp then
                typeLbl = op.cropDisplay
            end
            table.insert(self.detailOpsData, {
                isStraw = isStrawOp,
                isLive = op.isLive == true,
                typeLabel = typeLbl,
                machine = op.machine or "--",
                area = RHM_UnitConverter.formatArea(op.areaHa or 0, sys),
                harvest = ((op.harvL or 0) > 0) and string.format("%s (%.0f L)", RHM_UnitConverter.formatMass(op.harvT or 0, sys), op.harvL) or "--",
                loss = isLossEnabled and string.format("%.2f%%", lPct) or "OFF",
                lossPct = lPct,
                rank = string.format("[%s]", op.rank or "A"),
                rankRaw = op.rank or "A",
            })
        end
    end

    if self.detailOpsCountText then
        if opsMode ~= "all" and #compactOps > 0 then
            self.detailOpsCountText:setText(string.format("%d / %d %s", #self.detailOpsData, #compactOps, safeL10n("rhm_field_operations", "Operations")))
        else
            self.detailOpsCountText:setText(string.format("%d %s", #self.detailOpsData, safeL10n("rhm_field_operations", "Operations")))
        end
    end
    if self.detailOpsEmptyText then
        if #self.detailOpsData == 0 then
            self.detailOpsEmptyText:setText(safeL10n("rhm_fields_no_ops", "No recorded operations for this crop yet"))
            if self.detailOpsEmptyText.setVisible then self.detailOpsEmptyText:setVisible(true) end
        elseif self.detailOpsEmptyText.setVisible then
            self.detailOpsEmptyText:setVisible(false)
        end
    end
    if self.detailOpsTable then
        self.detailOpsTable:reloadData()
    end
end

-- ============================================================================
-- SmoothList DataSource & Delegate Callbacks (Handles BOTH fieldsTable & detailOpsTable)
