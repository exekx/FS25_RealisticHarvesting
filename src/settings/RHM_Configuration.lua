-- EN: Dynamically injects the RHM Package configuration into all combines.
-- UA: Динамічно ін'єктує конфігурацію RHM Пакетів у всі комбайни.

local modDirectory = g_currentModDirectory

-- EN: Helper to add store configurations from our custom XML
local function addNewStoreConfig(manager, superFunc, xmlFile, key, baseDir, customEnvironment, isMod, storeItem)
    local configurations, defaultConfigurationIds = superFunc(manager, xmlFile, key, baseDir, customEnvironment, isMod, storeItem)

    -- 1. Check if the vehicle is a genuine combine by inspecting its XML root nodes
    local isCombine = false
    if xmlFile ~= nil then
        local vType = xmlFile:getString("vehicle#type") or ""
        local vTypeLower = vType:lower()
        local storeCat = (storeItem ~= nil and storeItem.categoryName ~= nil) and tostring(storeItem.categoryName):lower() or ""

        local isCotton = (vTypeLower == "cottonharvester" or vTypeLower:find("cottonharvester", 1, true) ~= nil)
            or xmlFile:hasProperty("vehicle.cottonHarvester")
            or (storeCat == "cottonharvesters" or storeCat == "cottonvehicles")

        local isNonCombine = false

        if not isCotton then
            if xmlFile:hasProperty("vehicle.baler") or
               xmlFile:hasProperty("vehicle.pelletizer") or
               xmlFile:hasProperty("vehicle.baleShredder") or
               xmlFile:hasProperty("vehicle.baleWrapper") or
               xmlFile:hasProperty("vehicle.baleLoader") or
               xmlFile:hasProperty("vehicle.forageWagon") or
               xmlFile:hasProperty("vehicle.loaderWagon") then
                isNonCombine = true
            end

            if vTypeLower:find("baler") or vTypeLower:find("pellet") or vTypeLower:find("premos")
                or vTypeLower:find("baleshredder") or vTypeLower:find("biobaler") or vTypeLower:find("balegrab") then
                isNonCombine = true
            end

            if storeCat == "balers" or storeCat == "balersround" or storeCat == "balerssquare"
                or storeCat == "balewrappers" or storeCat == "baleloaders" or storeCat == "loaderwagons"
                or storeCat == "cottontransport" or storeCat == "round_balers" or storeCat == "square_balers"
                or storeCat == "bale_wrappers" or storeCat == "bale_loaders" or storeCat == "forage_wagons"
                or storeCat == "forage_wagon_vehicles" then
                isNonCombine = true
            end
        end

        if not isNonCombine then
            if isCotton or
               xmlFile:hasProperty("vehicle.combine") or
               xmlFile:hasProperty("vehicle.forageHarvester") or
               xmlFile:hasProperty("vehicle.rootCropHarvester") or
               xmlFile:hasProperty("vehicle.rootCropHaarvester") or
               xmlFile:hasProperty("vehicle.sugarCaneHarvester") then
                isCombine = true
            end
        end
    end

    -- 2. If it's a combine, inject our custom RHM Packages
    if isCombine then
        if configurations == nil then
            configurations = {}
            defaultConfigurationIds = defaultConfigurationIds or {}
        end

        -- Check if vehicle already has this configuration natively built-in
        if configurations["rhmPackage"] == nil then
            local configurationDescs = manager:getConfigurations()
            local configurationDesc = configurationDescs["rhmPackage"]

            if configurationDesc ~= nil then
                configurations["rhmPackage"] = {}

                local function round100(v)
                    return math.floor((v / 100.0) + 0.5) * 100
                end
                local basePrice = (storeItem ~= nil and tonumber(storeItem.price)) or 0
                if basePrice <= 0 and xmlFile ~= nil and xmlFile.getFloat ~= nil then
                    basePrice = xmlFile:getFloat("vehicle.storeData.price", 0) or 0
                end
                local p2, p3, p4 = 4500, 12000, 25000
                if basePrice > 0 then
                    p2 = round100(math.max(3000, math.min(12000, basePrice * 0.020)))
                    p3 = round100(math.max(7500, math.min(28000, basePrice * 0.045)))
                    p4 = round100(math.max(14000, math.min(55000, basePrice * 0.080)))
                end

                local packages = {
                    {name = "rhm_package_standard", price = 0,  isDefault = true},
                    {name = "rhm_package_sensor",   price = p2, isDefault = false},
                    {name = "rhm_package_yield",    price = p3, isDefault = false},
                    {name = "rhm_package_opti",     price = p4, isDefault = false}
                }

                for i, pkg in ipairs(packages) do
                    local configItem = configurationDesc.itemClass.new("rhmPackage")
                    configItem:setIndex(i)
                    configItem.name = g_i18n:hasText(pkg.name) and g_i18n:getText(pkg.name) or pkg.name
                    configItem.price = pkg.price
                    configItem.isDefault = pkg.isDefault
                    configItem.isSelectable = true
                    configItem.saveId = tostring(i)
                    configurations["rhmPackage"][i] = configItem
                end

                if defaultConfigurationIds ~= nil then
                    defaultConfigurationIds["rhmPackage"] = ConfigurationUtil.getDefaultConfigIdFromItems(configurations["rhmPackage"])
                end
            end
        end
    end

    return configurations, defaultConfigurationIds
end

-- EN: Register the configuration type "rhmPackage" if not exists
if g_vehicleConfigurationManager.configurations["rhmPackage"] == nil then
    g_vehicleConfigurationManager:addConfigurationType("rhmPackage", g_i18n:getText("rhm_configuration_title"), "rhmPackage", VehicleConfigurationItem)
    ConfigurationUtil.getConfigurationsFromXML = Utils.overwrittenFunction(ConfigurationUtil.getConfigurationsFromXML, addNewStoreConfig)
end

-- EN: Assign realistic Tier 1-4 telemetry packages to contract/mission combines on server spawn
--     based on store price/class with weighted randomness (persisted & MP-synced natively by FS25).
-- UA: Призначає реалістичний рівень телеметрії Tier 1-4 контрактним комбайнам при спавні на сервері.
local function pickContractCombineTier(storeItem, mission)
    local price = (storeItem and tonumber(storeItem.price)) or 0
    local vSize = (mission and mission.getVehicleSize and mission:getVehicleSize()) or "medium"
    local r = math.random()
    if (price > 0 and price < 200000) or (price <= 0 and vSize == "small") then
        return (r < 0.60) and 1 or 2
    elseif (price > 0 and price <= 420000) or (price <= 0 and vSize == "medium") then
        if r < 0.10 then return 1
        elseif r < 0.60 then return 2
        else return 3 end
    else
        if r < 0.10 then return 2
        elseif r < 0.65 then return 3
        else return 4 end
    end
end

if AbstractMission ~= nil and AbstractMission.spawnVehicle ~= nil and not AbstractMission._rhmTierHooked then
    AbstractMission._rhmTierHooked = true
    AbstractMission.spawnVehicle = Utils.overwrittenFunction(AbstractMission.spawnVehicle, function(self, superFunc, info)
        if self.isServer and info ~= nil and info.filename ~= nil and g_storeManager ~= nil then
            local storeItem = g_storeManager:getItemByXMLFilename(info.filename)
            local pkgConfigs = storeItem and storeItem.configurations and storeItem.configurations["rhmPackage"]
            if pkgConfigs ~= nil and #pkgConfigs >= 4 then
                local existingPkg = info.configurations and info.configurations["rhmPackage"]
                if existingPkg == nil then
                    local tier = pickContractCombineTier(storeItem, self)
                    local patchedConfigs = {}
                    if info.configurations ~= nil then
                        for k, v in pairs(info.configurations) do
                            patchedConfigs[k] = v
                        end
                    end
                    patchedConfigs["rhmPackage"] = tier
                    local patchedInfo = {}
                    for k, v in pairs(info) do
                        patchedInfo[k] = v
                    end
                    patchedInfo.configurations = patchedConfigs
                    if rhm_log then
                        rhm_log(string.format("RHM [Config]: Assigned Tier %d to contract combine %s (price=%.0f)", tier, tostring(storeItem.name or info.filename), tonumber(storeItem.price) or 0))
                    end
                    return superFunc(self, patchedInfo)
                end
            end
        end
        return superFunc(self, info)
    end)
end
