-- EN: Shared crop/field/straw formatting, sorting, and badge helpers for Shift+J Fields & Dossier views.
-- UA: Спільні хелпери форматування, сортування та бейджів культур/полів для вкладок Fields та Dossier (Shift+J).

RH_FieldsFormatters = {}

local COLOR_NEUTRAL = RH_UIColors.WHITE
local COLOR_DIM     = RH_UIColors.GRAY
local COLOR_CYAN    = RH_UIColors.CYAN

local FALLBACK_STRAW_CROPS = {
    WHEAT = true,
    BARLEY = true,
    OAT = true,
    RYE = true,
    TRITICALE = true,
    SPELT = true,
}

local STATUS_SORT_PRIORITY = {
    IN_PROGRESS = 1,
    READY       = 2,
    CONTRACT    = 2,
    GROWING     = 3,
    BARE        = 4,
    WITHERED    = 4,
    OWNED       = 4,
    COMPLETED   = 5,
    ENDED       = 5,
}

local safeL10n = RH_UIWidgets.tr

function RH_FieldsFormatters.formatCropDisplayName(cName)
    local disp = cName or "--"
    if disp == "" or disp == "--" or disp == "UNKNOWN" then
        return "--"
    end
    if g_fillTypeManager then
        local ft = g_fillTypeManager:getFillTypeByName(cName)
        if ft and ft.title and ft.title ~= "" then
            disp = ft.title
        end
    end
    if disp == cName and RH_CombineSettingsDatabase and RH_CombineSettingsDatabase.getCropDisplayName then
        disp = RH_CombineSettingsDatabase:getCropDisplayName(cName)
    end
    if RH_FieldScanner and RH_FieldScanner.sanitizeCropTitle then
        disp = RH_FieldScanner.sanitizeCropTitle(disp, cName)
    end
    return disp
end

function RH_FieldsFormatters.resolveCropPricePerLiter(cName, isStraw)
    local fallback = isStraw and 0.055 or 0.35
    if not cName or cName == "--" or cName == "UNKNOWN" then
        return fallback
    end
    if g_currentMission and g_currentMission.economyManager and g_fillTypeManager then
        local ftIdx = g_fillTypeManager:getFillTypeIndexByName(cName)
        if (not ftIdx or ftIdx == FillType.UNKNOWN) and isStraw then
            ftIdx = FillType.STRAW
        end
        if ftIdx and ftIdx ~= FillType.UNKNOWN and g_currentMission.economyManager.getPricePerLiter then
            local p = g_currentMission.economyManager:getPricePerLiter(ftIdx)
            if p and p > 0.001 then
                return p
            end
        end
    end
    return fallback
end

function RH_FieldsFormatters.resolveCropDensity(cName, isStraw)
    if RH_UnitConverter and RH_UnitConverter.getCropDensityTonsPerLiter then
        local d = RH_UnitConverter.getCropDensityTonsPerLiter(cName)
        if d and d > 0 then
            return d
        end
    end
    return isStraw and 0.00018 or 0.00075
end

function RH_FieldsFormatters.resolveSafeMassKg(liters, savedMassKg, densityTonsPerL, isStraw)
    local l = liters or 0
    local m = savedMassKg or 0
    if isStraw and l > 0 and (m <= 0 or (m / l) > 0.25) then
        local d = (densityTonsPerL and densityTonsPerL > 0 and densityTonsPerL <= 0.00025) and densityTonsPerL or 0.00006
        return l * d * 1000.0
    end
    if m > 0 then
        return m
    end
    return l * (densityTonsPerL or 0.00075) * 1000.0
end

function RH_FieldsFormatters.isStrawRecordCrop(cropName)
    if not cropName or cropName == "--" or cropName == "UNKNOWN" then
        return false
    end
    local u = string.upper(tostring(cropName))
    if u == "STRAW" or u == "STRAW_WINDROW" then
        return true
    end
    if string.find(u, "STRAW", 1, true) ~= nil then
        return true
    end
    return false
end

function RH_FieldsFormatters.isStrawProducingCrop(cropName)
    if not cropName or cropName == "--" or cropName == "UNKNOWN" then
        return false
    end
    local u = string.upper(tostring(cropName))
    if string.find(u, "GRASS", 1, true) or string.find(u, "HAY", 1, true)
       or string.find(u, "ALFALFA", 1, true) or string.find(u, "CLOVER", 1, true)
       or string.find(u, "MEADOW", 1, true) then
        return false
    end
    if g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByName then
        local ft = g_fruitTypeManager:getFruitTypeByName(u) or g_fruitTypeManager:getFruitTypeByName(cropName)
        if ft ~= nil and ft.index ~= nil and g_fruitTypeManager.getWindrowFillTypeIndexByFruitTypeIndex and FillType then
            local windrowFtIdx = g_fruitTypeManager:getWindrowFillTypeIndexByFruitTypeIndex(ft.index)
            if windrowFtIdx == FillType.STRAW then
                return true
            end
            if windrowFtIdx ~= nil and windrowFtIdx ~= FillType.UNKNOWN and g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex then
                local wName = g_fillTypeManager:getFillTypeNameByIndex(windrowFtIdx)
                if type(wName) == "string" and string.find(string.upper(wName), "STRAW", 1, true) ~= nil then
                    return true
                end
            end
            return false
        end
    end
    return FALLBACK_STRAW_CROPS[u] == true
end

function RH_FieldsFormatters.mapStatusToFilterKey(statusCode)
    if statusCode == "IN_PROGRESS" then
        return "active"
    elseif statusCode == "READY" or statusCode == "CONTRACT" then
        return "ready"
    elseif statusCode == "GROWING" or statusCode == "WITHERED" or statusCode == "BARE" or statusCode == "UNKNOWN" then
        return "growing"
    elseif statusCode == "COMPLETED" or statusCode == "ENDED" then
        return "harvested"
    end
    return "growing"
end

function RH_FieldsFormatters.sortFieldItems(items)
    table.sort(items, function(a, b)
        local pa = STATUS_SORT_PRIORITY[a.statusCode] or 4
        local pb = STATUS_SORT_PRIORITY[b.statusCode] or 4
        if pa ~= pb then
            return pa < pb
        end
        local ca = (a.isActiveContract == true) and 0 or 1
        local cb = (b.isActiveContract == true) and 0 or 1
        if ca ~= cb then
            return ca < cb
        end
        if (a.fieldId or 0) ~= (b.fieldId or 0) then
            return (a.fieldId or 0) < (b.fieldId or 0)
        end
        return tostring(a.crop) < tostring(b.crop)
    end)
end

function RH_FieldsFormatters.buildFieldBaseLabel(fieldId, isCustom, customIndex, clusterMembers)
    if isCustom then
        return string.format(safeL10n("rh_map_field_custom_fmt", "Custom Field #%d"), customIndex or math.abs(fieldId or 1))
    end
    local lbl = string.format(safeL10n("rh_field_format", "Field %d"), fieldId or 0)
    if clusterMembers and #clusterMembers > 1 then
        lbl = string.format("%s (%s)", lbl, table.concat(clusterMembers, ", "))
    end
    return lbl
end

function RH_FieldsFormatters.buildTypeBadge(isContract, isActiveContract)
    if isContract then
        if isActiveContract then
            return safeL10n("rh_fields_contract", "Contract"), COLOR_CYAN
        end
        return safeL10n("rh_fields_contract_past", "Past Contract"), COLOR_DIM
    end
    return safeL10n("rh_fields_owned", "Owned"), COLOR_NEUTRAL
end

function RH_FieldsFormatters.buildCombineDisplayNames(farm)
    local displayNames = {}
    if not (farm and farm.combineTrips) then
        return displayNames
    end
    local keys = {}
    for k, _ in pairs(farm.combineTrips) do
        table.insert(keys, k)
    end
    table.sort(keys)
    local modelCount = {}
    for _, k in ipairs(keys) do
        local fInfo = farm.fleetStats and farm.fleetStats[k]
        local rawBase = (fInfo and fInfo.name and fInfo.name ~= "" and fInfo.name) or k
        local baseName = (RH_HarvestTracker and RH_HarvestTracker.stripHelperSuffix)
            and RH_HarvestTracker.stripHelperSuffix(rawBase) or rawBase
        modelCount[baseName] = (modelCount[baseName] or 0) + 1
        if modelCount[baseName] > 1 then
            displayNames[k] = string.format("%s #%d", baseName, modelCount[baseName])
        else
            displayNames[k] = baseName
        end
    end
    return displayNames
end
