-- EN: Single canonical harvester vs non-combine classifier used across:
--     main.lua (TypeManager specialization injection), RH_StoreConfiguration (rhmPackage),
--     rhm_Combine (specialization runtime guard), and RHM_Api (external vehicle queries).
-- UA: Єдиний канонічний класифікатор комбайнів та не-комбайнів для:
--     main.lua (ін'єкція спеціалізацій), RH_StoreConfiguration (rhmPackage),
--     rhm_Combine (рантайм-перевірка) та RHM_Api (зовнішні запити техніки).

RH_CombineClassifier = {}

local EXCLUDED_TYPE_TOKENS = { "baler", "pellet", "premos", "baleshredder", "biobaler" }
local EXCLUDED_XML_TYPE_TOKENS = { "baler", "pellet", "premos", "baleshredder", "biobaler", "balegrab" }

local EXCLUDED_STORE_CATEGORIES = {
    balers = true,
    balersround = true,
    balerssquare = true,
    balewrappers = true,
    baleloaders = true,
    loaderwagons = true,
    cottontransport = true,
    round_balers = true,
    square_balers = true,
    bale_wrappers = true,
    bale_loaders = true,
    forage_wagons = true,
    forage_wagon_vehicles = true,
}

local function hasAnyToken(textLower, tokens)
    if not textLower or textLower == "" then
        return false
    end
    for i = 1, #tokens do
        if textLower:find(tokens[i], 1, true) ~= nil then
            return true
        end
    end
    return false
end

function RH_CombineClassifier.isExcludedSpecName(specName)
    local sLower = tostring(specName):lower()
    local shortName = sLower:match("([^%.]+)$") or sLower
    return shortName == "baler"
        or shortName:sub(-5) == "baler"
        or shortName:find("pelletizer", 1, true) ~= nil
        or shortName:find("baleshredder", 1, true) ~= nil
end

---EN: Used by main.lua TypeManager.validateTypes to decide if a vehicle type receives rhm_Combine.
function RH_CombineClassifier.isCombineTypeEntry(typeName, typeEntry)
    if typeEntry == nil or typeEntry.specializations == nil then
        return false
    end
    local specs = typeEntry.specializations
    local hasCombine = SpecializationUtil.hasSpecialization(Combine, specs)
    local hasForage = (ForageHarvester ~= nil and SpecializationUtil.hasSpecialization(ForageHarvester, specs))
    local typeLow = (typeName and typeName:lower()) or ""
    local hasCotton = (CottonHarvester ~= nil and SpecializationUtil.hasSpecialization(CottonHarvester, specs))
        or (typeLow:find("cottonharvester", 1, true) ~= nil)
        or (typeEntry.specializationsByName ~= nil
            and (typeEntry.specializationsByName["cottonharvester"] ~= nil
                or typeEntry.specializationsByName["cottonHarvester"] ~= nil))

    if not (hasCombine or hasForage or hasCotton) then
        return false
    end
    if hasCotton then
        return true
    end

    if Baler ~= nil and SpecializationUtil.hasSpecialization(Baler, specs) then
        return false
    end
    if hasAnyToken(typeLow, EXCLUDED_TYPE_TOKENS) then
        return false
    end
    if typeEntry.specializationsByName ~= nil then
        for sName, _ in pairs(typeEntry.specializationsByName) do
            if RH_CombineClassifier.isExcludedSpecName(sName) then
                return false
            end
        end
    end
    if typeEntry.specializationNames ~= nil then
        for _, sName in ipairs(typeEntry.specializationNames) do
            if RH_CombineClassifier.isExcludedSpecName(sName) then
                return false
            end
        end
    end
    return true
end

---EN: Used by RHM_Configuration (store XML hook) to decide if a vehicle receives rhmPackage tiers.
function RH_CombineClassifier.isCombineXML(xmlFile, storeItem)
    if xmlFile == nil then
        return false
    end
    local vTypeLower = (xmlFile:getString("vehicle#type") or ""):lower()
    local storeCat = (storeItem ~= nil and storeItem.categoryName ~= nil)
        and tostring(storeItem.categoryName):lower() or ""

    local isCotton = (vTypeLower == "cottonharvester" or vTypeLower:find("cottonharvester", 1, true) ~= nil)
        or xmlFile:hasProperty("vehicle.cottonHarvester")
        or (storeCat == "cottonharvesters" or storeCat == "cottonvehicles")

    if not isCotton then
        if xmlFile:hasProperty("vehicle.baler")
            or xmlFile:hasProperty("vehicle.pelletizer")
            or xmlFile:hasProperty("vehicle.baleShredder")
            or xmlFile:hasProperty("vehicle.baleWrapper")
            or xmlFile:hasProperty("vehicle.baleLoader")
            or xmlFile:hasProperty("vehicle.forageWagon")
            or xmlFile:hasProperty("vehicle.loaderWagon") then
            return false
        end
        if hasAnyToken(vTypeLower, EXCLUDED_XML_TYPE_TOKENS) then
            return false
        end
        if EXCLUDED_STORE_CATEGORIES[storeCat] then
            return false
        end
    end

    return isCotton
        or xmlFile:hasProperty("vehicle.combine")
        or xmlFile:hasProperty("vehicle.forageHarvester")
        or xmlFile:hasProperty("vehicle.rootCropHarvester")
        or xmlFile:hasProperty("vehicle.sugarCaneHarvester")
end

---EN: Runtime check for whether a loaded vehicle is a genuine harvester (used by rhm_Combine & RHM_Api).
function RH_CombineClassifier.isGenuineCombineVehicle(node, requireActiveSpec)
    if node == nil then
        return false
    end
    local storeItem = node.configFileName and g_storeManager and g_storeManager:getItemByXMLFilename(node.configFileName)
    local storeCat = (storeItem and storeItem.categoryName) and tostring(storeItem.categoryName):lower() or ""
    local typeLow = (node.typeName and node.typeName:lower()) or ""
    local isCotton = (node.spec_cottonHarvester ~= nil)
        or (CottonHarvester ~= nil and node.specializations ~= nil
            and SpecializationUtil.hasSpecialization(CottonHarvester, node.specializations))
        or (typeLow == "cottonharvester" or typeLow:find("cottonharvester", 1, true) ~= nil)
        or (node.xmlFile and node.xmlFile:hasProperty("vehicle.cottonHarvester"))
        or (storeCat == "cottonharvesters" or storeCat == "cottonvehicles")

    if not isCotton then
        if node.spec_baler ~= nil
            or node.spec_pelletizer ~= nil
            or node.spec_strawHarvestPelletizer ~= nil
            or node.spec_baleShredder ~= nil then
            return false
        end
        if hasAnyToken(typeLow, EXCLUDED_TYPE_TOKENS) then
            return false
        end
        if node.xmlFile and (node.xmlFile:hasProperty("vehicle.baler")
            or node.xmlFile:hasProperty("vehicle.pelletizer")
            or node.xmlFile:hasProperty("vehicle.baleShredder")) then
            return false
        end
    end

    if requireActiveSpec == false then
        return true
    end
    return (node.spec_rhm_Combine ~= nil and node.spec_rhm_Combine.isRhmCombine == true)
        or node.spec_combine ~= nil
        or node.spec_forageHarvester ~= nil
        or node.spec_cottonHarvester ~= nil
        or node.spec_sugarCaneHarvester ~= nil
end
