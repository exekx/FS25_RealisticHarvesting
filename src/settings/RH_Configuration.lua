-- EN: Dynamically injects the RH Package configuration into all combines.
-- UA: Динамічно ін'єктує конфігурацію RH Пакетів у всі комбайни.

-- EN: Helper to add store configurations from our custom XML
local function addNewStoreConfig(manager, superFunc, xmlFile, key, baseDir, customEnvironment, isMod, storeItem)
    local configurations, defaultConfigurationIds = superFunc(manager, xmlFile, key, baseDir, customEnvironment, isMod, storeItem)

    -- 1. Check if the vehicle is a genuine combine via canonical RH_CombineClassifier
    local isCombine = RH_CombineClassifier.isCombineXML(xmlFile, storeItem)

    -- 2. If it's a combine, inject our custom RH Packages
    if isCombine then
        if configurations == nil then
            configurations = {}
            defaultConfigurationIds = defaultConfigurationIds or {}
        end

        -- Check if vehicle already has this configuration natively built-in
        if configurations["rhPackage"] == nil then
            local configurationDescs = manager:getConfigurations()
            local configurationDesc = configurationDescs["rhPackage"]

            if configurationDesc ~= nil then
                configurations["rhPackage"] = {}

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
                    {name = "rh_package_standard", price = 0,  isDefault = true},
                    {name = "rh_package_sensor",   price = p2, isDefault = false},
                    {name = "rh_package_yield",    price = p3, isDefault = false},
                    {name = "rh_package_opti",     price = p4, isDefault = false}
                }

                for i, pkg in ipairs(packages) do
                    local configItem = configurationDesc.itemClass.new("rhPackage")
                    configItem:setIndex(i)
                    configItem.name = g_i18n:hasText(pkg.name) and g_i18n:getText(pkg.name) or pkg.name
                    configItem.price = pkg.price
                    configItem.isDefault = pkg.isDefault
                    configItem.isSelectable = true
                    configItem.saveId = tostring(i)
                    configurations["rhPackage"][i] = configItem
                end

                if defaultConfigurationIds ~= nil then
                    defaultConfigurationIds["rhPackage"] = ConfigurationUtil.getDefaultConfigIdFromItems(configurations["rhPackage"])
                end
            end
        end
    end

    return configurations, defaultConfigurationIds
end

-- EN: Register the configuration type "rhPackage" if not exists
if g_vehicleConfigurationManager.configurations["rhPackage"] == nil then
    g_vehicleConfigurationManager:addConfigurationType("rhPackage", g_i18n:getText("rh_configuration_title"), "rhPackage", VehicleConfigurationItem)
    ConfigurationUtil.getConfigurationsFromXML = Utils.overwrittenFunction(ConfigurationUtil.getConfigurationsFromXML, addNewStoreConfig)
end

-- EN: Seamlessly migrate legacy "rhmPackage" savegame configuration entries to "rhPackage".
-- UA: Безшовна міграція застарілих записів конфігурації "rhmPackage" зі збережень у "rhPackage".
if ConfigurationUtil ~= nil and ConfigurationUtil.loadConfigurationsFromXMLFile ~= nil and not ConfigurationUtil._rhPkgMigrationHooked then
    ConfigurationUtil._rhPkgMigrationHooked = true
    ConfigurationUtil.loadConfigurationsFromXMLFile = Utils.overwrittenFunction(
        ConfigurationUtil.loadConfigurationsFromXMLFile,
        function(configFileName, superFunc, xmlFile, key)
            local configurations, boughtConfigurations, configurationData = superFunc(configFileName, xmlFile, key)
            if configurations ~= nil and configurations["rhPackage"] == nil and xmlFile ~= nil and key ~= nil then
                local item = g_storeManager and g_storeManager.getItemByXMLFilename and g_storeManager:getItemByXMLFilename(configFileName)
                if item ~= nil and item.configurations ~= nil and item.configurations["rhPackage"] ~= nil then
                    for _, configKey in xmlFile:iterator(key) do
                        if xmlFile:getValue(configKey .. "#name") == "rhmPackage" then
                            local idNum = tonumber(xmlFile:getValue(configKey .. "#id"))
                            if idNum ~= nil and idNum >= 1 and idNum <= 4 then
                                local tierId = math.floor(idNum)
                                configurations["rhPackage"] = tierId
                                boughtConfigurations = boughtConfigurations or {}
                                boughtConfigurations["rhPackage"] = boughtConfigurations["rhPackage"] or {}
                                boughtConfigurations["rhPackage"][tierId] = true
                            end
                        end
                    end
                end
            end
            return configurations, boughtConfigurations, configurationData
        end
    )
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

if AbstractMission ~= nil and AbstractMission.spawnVehicle ~= nil and not AbstractMission._rhTierHooked then
    AbstractMission._rhTierHooked = true
    AbstractMission.spawnVehicle = Utils.overwrittenFunction(AbstractMission.spawnVehicle, function(self, superFunc, info)
        if self.isServer and info ~= nil and info.filename ~= nil and g_storeManager ~= nil then
            local storeItem = g_storeManager:getItemByXMLFilename(info.filename)
            local pkgConfigs = storeItem and storeItem.configurations and storeItem.configurations["rhPackage"]
            if pkgConfigs ~= nil and #pkgConfigs >= 4 then
                local existingPkg = info.configurations and info.configurations["rhPackage"]
                if existingPkg == nil then
                    local tier = pickContractCombineTier(storeItem, self)
                    local patchedConfigs = {}
                    if info.configurations ~= nil then
                        for k, v in pairs(info.configurations) do
                            patchedConfigs[k] = v
                        end
                    end
                    patchedConfigs["rhPackage"] = tier
                    local patchedInfo = {}
                    for k, v in pairs(info) do
                        patchedInfo[k] = v
                    end
                    patchedInfo.configurations = patchedConfigs
                    if rh_log then
                        rh_log(string.format("RH [Config]: Assigned Tier %d to contract combine %s (price=%.0f)", tier, tostring(storeItem.name or info.filename), tonumber(storeItem.price) or 0))
                    end
                    return superFunc(self, patchedInfo)
                end
            end
        end
        return superFunc(self, info)
    end)
end
