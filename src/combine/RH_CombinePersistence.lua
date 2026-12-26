-- EN: XML schema registration and savegame serialization for RH_Combine.
-- UA: Реєстрація XML-схеми та серіалізація збереження для RH_Combine.

RH_Combine = RH_Combine or {}

-- EN: Registers XML paths for vehicle config (shop/modDesc XML). Persists combine settings per-vehicle.
-- UA: Реєструє шляхи XML для конфігурації засобу (XML магазину/modDesc). Зберігає налаштування комбайна для кожного засобу.
function RH_Combine.registerXMLPaths(schema, basePath)
    local cur = basePath .. ".combineMemory.current"
    schema:register(XMLValueType.STRING, cur .. "#currentCrop",     "Current crop", "")
    schema:register(XMLValueType.INT,    cur .. "#fan",             "Fan", 50)
    schema:register(XMLValueType.INT,    cur .. "#upperSieve",      "Upper sieve", 50)
    schema:register(XMLValueType.INT,    cur .. "#lowerSieve",      "Lower sieve", 50)
    schema:register(XMLValueType.INT,    cur .. "#rotor",           "Rotor", 50)
    schema:register(XMLValueType.INT,    cur .. "#feeder",          "Feeder", 50)
    schema:register(XMLValueType.INT,    cur .. "#concave",         "Concave clearance", 50)
    schema:register(XMLValueType.STRING, cur .. "#threshingType",   "Threshing system type", "grain")
    schema:register(XMLValueType.INT,    cur .. "#chopLength",      "Forage chop length", 50)
    schema:register(XMLValueType.INT,    cur .. "#kernelProcessor", "Kernel processor clearance", 50)
    schema:register(XMLValueType.INT,    cur .. "#blower",          "Discharge blower accelerator", 50)
    schema:register(XMLValueType.INT,    cur .. "#shakingIntensity","Root shaking intensity", 50)
    schema:register(XMLValueType.INT,    cur .. "#targetEngineLoad", "Target engine load", 90)
    schema:register(XMLValueType.BOOL,   cur .. "#isCalibrated",    "Combine calibration status", true)
    schema:register(XMLValueType.STRING, cur .. "#calibratedCrops", "List of calibrated crops", "")
    schema:register(XMLValueType.BOOL,   cur .. "#playerAutoTrim",  "Player Auto-Trim enabled (Tier 4)", false)
    schema:register(XMLValueType.BOOL,   cur .. "#antiSlugEnabled", "Active Anti-Slug enabled (Tier 4)", false)
    schema:register(XMLValueType.INT,    cur .. "#harvestStrategy", "Tier 4 harvest strategy (1..3)", 1)
    schema:register(XMLValueType.STRING, cur .. "#machineId",       "Persistent machine identifier", "")

    local tripKey = basePath .. ".trip"
    schema:register(XMLValueType.INT,    tripKey .. "#fieldId",          "Active harvest field id", 0)
    schema:register(XMLValueType.STRING, tripKey .. "#cropName",         "Active harvest crop name", "--")
    schema:register(XMLValueType.INT,    tripKey .. "#fillTypeIndex",    "Active harvest fill type index", FillType.UNKNOWN)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#harvestedAreaHa",  "Active harvested area in hectares", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#harvestedLiters",  "Active harvested volume in liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#harvestedMassKg",  "Active harvested mass in kg", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#lostLiters",       "Active grain loss volume in liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#lossMoney",        "Active grain loss in money", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#fuelUsedL",        "Active fuel consumed in liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#sessionDuration",  "Active harvesting duration in seconds", 0)
    schema:register(XMLValueType.STRING, tripKey .. "#efficiencyRank",   "Active efficiency rank", "A")
    schema:register(XMLValueType.BOOL,   tripKey .. "#isActive",         "Active harvesting status", false)
    schema:register(XMLValueType.BOOL,   tripKey .. "#isContract",       "Contract field work flag", false)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#avgSpeedSum",      "Average speed accumulator", 0)
    schema:register(XMLValueType.INT,    tripKey .. "#avgSpeedCount",    "Average speed samples count", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#avgLoadSum",       "Average load accumulator", 0)
    schema:register(XMLValueType.INT,    tripKey .. "#avgLoadCount",     "Average load samples count", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#tankMoisturePct",  "Weighted average moisture of grain in hopper", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#tankImpurityPct",  "Weighted average impurity of crop in hopper", -1)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#tankCrackedPct",   "Weighted average cracked/damaged crop in hopper", -1)
    schema:register(XMLValueType.FLOAT,  tripKey .. "#tankContractRatio","Weighted fraction of contract crop in hopper", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. ".reasons#speed",    "Speed loss liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. ".reasons#settings", "Settings loss liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. ".reasons#moisture", "Moisture loss liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. ".reasons#wear",     "Wear loss liters", 0)
    schema:register(XMLValueType.FLOAT,  tripKey .. ".reasons#slope",    "Slope loss liters", 0)

    local clogKey = basePath .. ".clog"
    schema:register(XMLValueType.FLOAT,  clogKey .. "#level", "Clogging buildup percentage", 0)
    schema:register(XMLValueType.INT,    clogKey .. "#state", "Clogging severity state", 0)
    schema:register(XMLValueType.INT,    clogKey .. "#cause", "Clogging primary cause code", 0)
end

-- EN: Mirrors registerXMLPaths for the savegame vehicles.xml schema.
--     Called automatically by FS25 for every specialization when the savegame schema is registered.
-- UA: Дзеркально дублює registerXMLPaths для схеми vehicles.xml збереження.
--     Викликається автоматично FS25 для кожної спеціалізації при реєстрації схеми збереження.
function RH_Combine.registerSavegameXMLPaths(schema, basePath)
    RH_Combine.registerXMLPaths(schema, basePath)
end

-- EN: Registers event listeners for the spec's lifecycle hooks:
--     onLoad, onUpdateTick, onDraw, stream read/write, XML save/load, input actions.
--     Also registers savegame XML schema paths via Vehicle.xmlSchemaSavegame as a critical fix
--     for programmatically-added specializations that are otherwise missed.
-- UA: Реєструє подій-прислухачі для хуків життєвого циклу спец:
--     onLoad, onUpdateTick, onDraw, читання/запис потоків, XML збереження/завантаження, дії вводу.
--     Також реєструє шляхи XML схеми збереження через Vehicle.xmlSchemaSavegame як критичне виправлення
--     для спеціалізацій доданих програмно, які інакше пропускаються.

function RH_Combine:saveToXMLFile(xmlFile, key, usedModNames)
    local spec = self.spec_rh_Combine
    if not spec or not spec.combineMemory then return end

    local cur = key .. ".combineMemory.current"
    local mem = spec.combineMemory
    local settings = mem.currentSettings or {}

    xmlFile:setValue(cur .. "#currentCrop",        mem.currentCrop or "")
    xmlFile:setValue(cur .. "#fan",                settings.fan or 50)
    xmlFile:setValue(cur .. "#upperSieve",         settings.upperSieve or 50)
    xmlFile:setValue(cur .. "#lowerSieve",         settings.lowerSieve or 50)
    xmlFile:setValue(cur .. "#rotor",              settings.rotor or 50)
    local feederVal = settings.feeder or settings.concave or 50
    xmlFile:setValue(cur .. "#feeder",             feederVal)
    xmlFile:setValue(cur .. "#concave",            feederVal)
    xmlFile:setValue(cur .. "#threshingType",      spec.threshingType or "grain")
    if settings.chopLength ~= nil then xmlFile:setValue(cur .. "#chopLength", settings.chopLength) end
    if settings.kernelProcessor ~= nil then xmlFile:setValue(cur .. "#kernelProcessor", settings.kernelProcessor) end
    if settings.blower ~= nil then xmlFile:setValue(cur .. "#blower", settings.blower) end
    if settings.shakingIntensity ~= nil then xmlFile:setValue(cur .. "#shakingIntensity", settings.shakingIntensity) end
    xmlFile:setValue(cur .. "#targetEngineLoad",   settings.targetEngineLoad or 90)

    local isCalib = (mem.isCalibrated == true) or (mem.hasManualTuning == true) or (mem.calibratedCrops ~= nil and mem.currentCrop ~= nil and mem.calibratedCrops[mem.currentCrop] == true)
    xmlFile:setValue(cur .. "#isCalibrated",       isCalib == true)

    local calibList = {}
    if mem.calibratedCrops then
        for crop, flag in pairs(mem.calibratedCrops) do
            if flag then
                table.insert(calibList, crop)
            end
        end
    end
    if #calibList > 0 then
        xmlFile:setValue(cur .. "#calibratedCrops", table.concat(calibList, " "))
    end
    xmlFile:setValue(cur .. "#playerAutoTrim",  mem.playerAutoTrim == true)
    xmlFile:setValue(cur .. "#antiSlugEnabled", mem.antiSlugEnabled == true)
    xmlFile:setValue(cur .. "#harvestStrategy", math.max(1, math.min(3, mem.harvestStrategy or 1)))

    if spec.machineId and spec.machineId ~= "" and not spec.machineId:find("#%d+$") and not spec.machineId:find("_net%d+$") then
        xmlFile:setValue(cur .. "#machineId", spec.machineId)
    end

    -- Persist tank moisture/quality/contract ratio even if spec.trip is nil
    local tKeyTank = key .. ".trip"
    xmlFile:setValue(tKeyTank .. "#tankMoisturePct",  spec.tankMoisturePct or 0)
    xmlFile:setValue(tKeyTank .. "#tankImpurityPct",  (spec.tankImpurityPct ~= nil) and spec.tankImpurityPct or -1)
    xmlFile:setValue(tKeyTank .. "#tankCrackedPct",   (spec.tankCrackedPct ~= nil) and spec.tankCrackedPct or -1)
    xmlFile:setValue(tKeyTank .. "#tankContractRatio",spec.tankContractRatio or 0)

    -- Save active trip odometer directly in vehicles.xml
    local trip = spec.trip
    if trip then
        local tKey = key .. ".trip"
        xmlFile:setValue(tKey .. "#fieldId",          trip.fieldId or 0)
        xmlFile:setValue(tKey .. "#cropName",         trip.cropName or "--")
        xmlFile:setValue(tKey .. "#fillTypeIndex",    trip.fillTypeIndex or FillType.UNKNOWN)
        xmlFile:setValue(tKey .. "#harvestedAreaHa",  trip.harvestedAreaHa or 0)
        xmlFile:setValue(tKey .. "#harvestedLiters",  trip.harvestedLiters or 0)
        xmlFile:setValue(tKey .. "#harvestedMassKg",  trip.harvestedMassKg or 0)
        xmlFile:setValue(tKey .. "#lostLiters",       trip.lostLiters or 0)
        xmlFile:setValue(tKey .. "#lossMoney",        trip.lossMoney or 0)
        xmlFile:setValue(tKey .. "#fuelUsedL",        trip.fuelUsedL or 0)
        xmlFile:setValue(tKey .. "#sessionDuration",  trip.sessionDuration or 0)
        xmlFile:setValue(tKey .. "#efficiencyRank",   trip.efficiencyRank or "A")
        xmlFile:setValue(tKey .. "#isActive",         trip.isActive == true)
        xmlFile:setValue(tKey .. "#isContract",       trip.isContract == true)
        xmlFile:setValue(tKey .. "#avgSpeedSum",      trip.avgSpeedSum or 0)
        xmlFile:setValue(tKey .. "#avgSpeedCount",    trip.avgSpeedCount or 0)
        xmlFile:setValue(tKey .. "#avgLoadSum",       trip.avgLoadSum or 0)
        xmlFile:setValue(tKey .. "#avgLoadCount",     trip.avgLoadCount or 0)
        if trip.reasons then
            xmlFile:setValue(tKey .. ".reasons#speed",    trip.reasons.speed or 0)
            xmlFile:setValue(tKey .. ".reasons#settings", trip.reasons.settings or 0)
            xmlFile:setValue(tKey .. ".reasons#moisture", trip.reasons.moisture or 0)
            xmlFile:setValue(tKey .. ".reasons#wear",     trip.reasons.wear or 0)
            xmlFile:setValue(tKey .. ".reasons#slope",    trip.reasons.slope or 0)
        end
    end

    if spec.cloggingSystem then
        local cKey = key .. ".clog"
        xmlFile:setValue(cKey .. "#level", spec.cloggingSystem.clogLevel or 0)
        xmlFile:setValue(cKey .. "#state", spec.cloggingSystem.clogState or 0)
        xmlFile:setValue(cKey .. "#cause", spec.cloggingSystem.clogCause or 0)
    end

    rh_log(string.format("RH [Combine]: RH: [SAVE] Saved combine state for %s: crop=%s, fan=%s, upper=%s, lower=%s, rotor=%s, feeder=%s, load=%s, tripLiters=%.0f", 
        self:getName() or "?",
        tostring(mem.currentCrop),
        tostring(settings.fan),
        tostring(settings.upperSieve),
        tostring(settings.lowerSieve),
        tostring(settings.rotor),
        tostring(settings.feeder),
        tostring(settings.targetEngineLoad),
        trip and trip.harvestedLiters or 0))
end

---Завантаження стану з savegame
function RH_Combine:loadFromSavegame(savegame)
    if not savegame or not savegame.xmlFile or not savegame.key then
        return false
    end
    if savegame.resetVehicles then
        return false
    end

    local spec = self.spec_rh_Combine
    if not spec or not spec.combineMemory then
        return false
    end

    local xmlFile = savegame.xmlFile
    local modName = g_currentModName 
        or (g_realisticHarvestManager and g_realisticHarvestManager.modName)
        or "FS25_RealisticHarvesting"

    local function readInt(path, def)
        if not xmlFile:hasProperty(path) then
            return def
        end
        local val = nil
        if xmlFile.getInt then
            val = xmlFile:getInt(path)
        elseif XMLValueType and XMLValueType.INT then
            val = xmlFile:getValue(path, XMLValueType.INT)
        else
            val = xmlFile:getValue(path)
        end
        return (val ~= nil and tonumber(val)) or def
    end

    local function readFloat(path, def)
        if not xmlFile:hasProperty(path) then
            return def
        end
        local val = nil
        if xmlFile.getFloat then
            val = xmlFile:getFloat(path)
        elseif XMLValueType and XMLValueType.FLOAT then
            val = xmlFile:getValue(path, XMLValueType.FLOAT)
        else
            val = xmlFile:getValue(path)
        end
        return (val ~= nil and tonumber(val)) or def
    end

    local function readString(path, def)
        if not xmlFile:hasProperty(path) then
            return def
        end
        local val = nil
        if xmlFile.getString then
            val = xmlFile:getString(path)
        elseif XMLValueType and XMLValueType.STRING then
            val = xmlFile:getValue(path, XMLValueType.STRING)
        else
            val = xmlFile:getValue(path)
        end
        return (val ~= nil and tostring(val)) or def
    end

    local function readBool(path, def)
        if not xmlFile:hasProperty(path) then
            return def
        end
        local val = nil
        if xmlFile.getBool then
            val = xmlFile:getBool(path)
        elseif XMLValueType and XMLValueType.BOOL then
            val = xmlFile:getValue(path, XMLValueType.BOOL)
        else
            val = xmlFile:getValue(path)
        end
        if val == nil then return def end
        if type(val) == "boolean" then return val end
        return tostring(val):lower() == "true"
    end

    local candidateKeys = {
        savegame.key .. ".combineMemory.current",
        string.format("%s.%s.rh_Combine.combineMemory.current", savegame.key, modName),
        string.format("%s.FS25_RealisticHarvesting.rh_Combine.combineMemory.current", savegame.key),
        string.format("%s.rh_Combine.combineMemory.current", savegame.key),
        string.format("%s.%s.rhm_Combine.combineMemory.current", savegame.key, modName),
        string.format("%s.FS25_RealisticHarvesting.rhm_Combine.combineMemory.current", savegame.key),
        string.format("%s.rhm_Combine.combineMemory.current", savegame.key),
        string.format("%s.combineMemory.current", savegame.key),
    }

    local cur = nil
    for _, path in ipairs(candidateKeys) do
        if xmlFile:hasProperty(path) then
            cur = path
            break
        end
    end

    local tripCandidateKeys = {
        savegame.key .. ".trip",
        string.format("%s.%s.rh_Combine.trip", savegame.key, modName),
        string.format("%s.FS25_RealisticHarvesting.rh_Combine.trip", savegame.key),
        string.format("%s.rh_Combine.trip", savegame.key),
        string.format("%s.%s.rhm_Combine.trip", savegame.key, modName),
        string.format("%s.FS25_RealisticHarvesting.rhm_Combine.trip", savegame.key),
        string.format("%s.rhm_Combine.trip", savegame.key),
    }

    local tripKey = nil
    for _, path in ipairs(tripCandidateKeys) do
        if xmlFile:hasProperty(path) then
            tripKey = path
            break
        end
    end

    if not cur and not tripKey then
        rh_log(string.format("RH [Combine]: RH: [LOAD] No saved combine settings or trip found for %s in savegame (tested key: %s)",
            self:getFullName() or "?", tostring(candidateKeys[2])))
        return false
    end

    if cur then
        local savedCrop = readString(cur .. "#currentCrop", "")
        if savedCrop and savedCrop ~= "" then
            spec.combineMemory.currentCrop = savedCrop
            if spec.loadCalculator then
                spec.loadCalculator.currentCrop = savedCrop
            end
        end

        local curSettings = spec.combineMemory.currentSettings
        if curSettings then
            local loadedFan = readInt(cur .. "#fan", nil)
            local loadedUpper = readInt(cur .. "#upperSieve", nil)
            local loadedLower = readInt(cur .. "#lowerSieve", nil)
            local loadedRotor = readInt(cur .. "#rotor", nil)
            local loadedFeeder = readInt(cur .. "#feeder", nil)
            local loadedConcave = readInt(cur .. "#concave", nil)
            local loadedChopLength = readInt(cur .. "#chopLength", nil)
            local loadedKernel = readInt(cur .. "#kernelProcessor", nil)
            local loadedBlower = readInt(cur .. "#blower", nil)
            local loadedShaking = readInt(cur .. "#shakingIntensity", nil)
            local loadedTargetLoad = readInt(cur .. "#targetEngineLoad", nil)

            if loadedFan ~= nil then curSettings.fan = loadedFan end
            if loadedUpper ~= nil then curSettings.upperSieve = loadedUpper end
            if loadedLower ~= nil then curSettings.lowerSieve = loadedLower end
            if loadedRotor ~= nil then curSettings.rotor = loadedRotor end
            if loadedFeeder ~= nil then
                curSettings.feeder = loadedFeeder
                curSettings.concave = loadedFeeder
            elseif loadedConcave ~= nil then
                curSettings.concave = loadedConcave
                curSettings.feeder = loadedConcave
            end
            if loadedChopLength ~= nil then curSettings.chopLength = loadedChopLength end
            if loadedKernel ~= nil then curSettings.kernelProcessor = loadedKernel end
            if loadedBlower ~= nil then curSettings.blower = loadedBlower end
            if loadedShaking ~= nil then curSettings.shakingIntensity = loadedShaking end
            if loadedTargetLoad ~= nil then curSettings.targetEngineLoad = loadedTargetLoad end

            local loadedThreshType = readString(cur .. "#threshingType", nil)
            if loadedThreshType and loadedThreshType ~= "" then
                if loadedThreshType == "forage" or loadedThreshType == "root" or loadedThreshType == "cotton" or loadedThreshType == "grape" or loadedThreshType == "olive" then
                    spec.threshingType = loadedThreshType
                else
                    spec.threshingType = "grain"
                end
                if spec.loadCalculator then spec.loadCalculator.threshingType = spec.threshingType end
                if spec.combineMemory then spec.combineMemory.threshingType = spec.threshingType end
            end
        end

        local isCalibrated = readBool(cur .. "#isCalibrated", true)
        spec.combineMemory.isCalibrated = isCalibrated
        spec.combineMemory.hasManualTuning = isCalibrated
        spec.combineMemory.calibratedCrops = spec.combineMemory.calibratedCrops or {}

        if savedCrop and savedCrop ~= "" then
            spec.combineMemory.calibratedCrops[savedCrop] = isCalibrated
            if isCalibrated then
                spec._lastAiTunedCrop = savedCrop
                spec._lastAiClientTunedCrop = savedCrop
            else
                spec._lastAiTunedCrop = nil
                spec._lastAiClientTunedCrop = nil
            end
        end

        local savedCalibCropsStr = readString(cur .. "#calibratedCrops", "")
        if savedCalibCropsStr and savedCalibCropsStr ~= "" then
            for crop in string.gmatch(savedCalibCropsStr, "%S+") do
                spec.combineMemory.calibratedCrops[crop] = true
            end
        end
        spec.combineMemory.playerAutoTrim = readBool(cur .. "#playerAutoTrim", false)
        spec.combineMemory.antiSlugEnabled = readBool(cur .. "#antiSlugEnabled", false)
        spec.combineMemory.harvestStrategy = math.max(1, math.min(3, readInt(cur .. "#harvestStrategy", 1)))

        local savedMachineId = readString(cur .. "#machineId", nil)
        if savedMachineId and savedMachineId ~= "" and not savedMachineId:find("#%d+$") and not savedMachineId:find("_net%d+$") then
            spec.machineId = savedMachineId
        end

        self._rhSettingsLoadedFromSavegame = true

        Logging.info(string.format("RH: [SAVEGAME] Restored %s: crop=%s (calibrated=%s)", 
            tostring(self:getFullName()),
            tostring(spec.combineMemory.currentCrop or "none"),
            tostring(spec.combineMemory.isCalibrated == true)))
    end

    if tripKey then
        local savedTrip = {
            fieldId          = readInt(tripKey .. "#fieldId", 0),
            cropName         = readString(tripKey .. "#cropName", "--"),
            fillTypeIndex    = readInt(tripKey .. "#fillTypeIndex", FillType.UNKNOWN),
            harvestedAreaHa  = readFloat(tripKey .. "#harvestedAreaHa", 0),
            harvestedLiters  = readFloat(tripKey .. "#harvestedLiters", 0),
            harvestedMassKg  = readFloat(tripKey .. "#harvestedMassKg", 0),
            lostLiters       = readFloat(tripKey .. "#lostLiters", 0),
            lossMoney        = readFloat(tripKey .. "#lossMoney", 0),
            fuelUsedL        = readFloat(tripKey .. "#fuelUsedL", 0),
            sessionDuration  = readFloat(tripKey .. "#sessionDuration", 0),
            efficiencyRank   = readString(tripKey .. "#efficiencyRank", "A"),
            isActive         = readBool(tripKey .. "#isActive", false),
            isContract       = readBool(tripKey .. "#isContract", false),
            avgSpeedSum      = readFloat(tripKey .. "#avgSpeedSum", 0),
            avgSpeedCount    = readInt(tripKey .. "#avgSpeedCount", 0),
            avgLoadSum       = readFloat(tripKey .. "#avgLoadSum", 0),
            avgLoadCount     = readInt(tripKey .. "#avgLoadCount", 0),
            reasons          = {
                speed    = readFloat(tripKey .. ".reasons#speed", 0),
                settings = readFloat(tripKey .. ".reasons#settings", 0),
                moisture = readFloat(tripKey .. ".reasons#moisture", 0),
                wear     = readFloat(tripKey .. ".reasons#wear", 0),
                slope    = readFloat(tripKey .. ".reasons#slope", 0)
            }
        }
        spec.trip = savedTrip

        local savedTankM = readFloat(tripKey .. "#tankMoisturePct", 0)
        if savedTankM ~= nil and savedTankM > 0 then
            spec.tankMoisturePct = savedTankM
        end
        local savedTankImp = readFloat(tripKey .. "#tankImpurityPct", -1)
        if savedTankImp ~= nil and savedTankImp >= 0 then
            spec.tankImpurityPct = savedTankImp
        end
        local savedTankCrk = readFloat(tripKey .. "#tankCrackedPct", -1)
        if savedTankCrk ~= nil and savedTankCrk >= 0 then
            spec.tankCrackedPct = savedTankCrk
        end
        local savedTankCont = readFloat(tripKey .. "#tankContractRatio", 0)
        if savedTankCont ~= nil and savedTankCont > 0 then
            spec.tankContractRatio = savedTankCont
        end
        if spec.data and spec.tankImpurityPct ~= nil then
            RH_Combine.syncCropMoistureThresholds(self, spec)
            spec.data.hasQualitySupport = true
            spec.data.impurityPct = spec.tankImpurityPct
            spec.data.crackedPct = spec.tankCrackedPct or 0
            local mTypeLoad = (spec.combineMemory and spec.combineMemory.machineType) or spec.machineType or "grain"
            local isRootLoad = (mTypeLoad == "root" or spec.data.moistureMode == "soil")
            local hasExtLoad = (RH_MoistureAdapter and RH_MoistureAdapter.hasExternalPricingProvider
                and RH_MoistureAdapter.hasExternalPricingProvider()) or false
            local isMoistLoad = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
                and g_realisticHarvestManager.settings.enableMoisture == false)
            local mRefLoad = isRootLoad and 0.0 or (spec.tankMoisturePct or 0)
            if RH_CombineMemory and RH_CombineMemory.computeCropQualityGrade then
                spec.data.grainGrade = RH_CombineMemory.computeCropQualityGrade(
                    spec.data.impurityPct, spec.data.crackedPct, mRefLoad,
                    spec.data.moistureLimit or 14.5, isRootLoad or hasExtLoad or (not isMoistLoad)
                )
            end
        end

        local farmId = self:getOwnerFarmId()
        local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
        if tracker and farmId and farmId ~= 0 then
            local farmData = tracker:getFarmData(farmId)
            if farmData then
                farmData.combineTrips = farmData.combineTrips or {}
                local machineKey = RH_HarvestTracker.getMachineKey(self)
                if machineKey then
                    farmData.combineTrips[machineKey] = savedTrip
                end
            end
        end

        rh_log(string.format("RH [Combine]: RH: [LOAD] Restored vehicle trip odometer from savegame for %s: area=%.2f ha, liters=%.0f L, fuel=%.1f L",
            self:getFullName() or "?", savedTrip.harvestedAreaHa or 0, savedTrip.harvestedLiters or 0, savedTrip.fuelUsedL or 0))
    end

    if spec.cloggingSystem then
        local cCandidateKeys = {
            savegame.key .. ".clog",
            string.format("%s.%s.rh_Combine.clog", savegame.key, modName),
            string.format("%s.FS25_RealisticHarvesting.rh_Combine.clog", savegame.key),
            string.format("%s.rh_Combine.clog", savegame.key),
            string.format("%s.%s.rhm_Combine.clog", savegame.key, modName),
            string.format("%s.FS25_RealisticHarvesting.rhm_Combine.clog", savegame.key),
            string.format("%s.rhm_Combine.clog", savegame.key),
        }
        for _, cKey in ipairs(cCandidateKeys) do
            if xmlFile:hasProperty(cKey) then
                spec.cloggingSystem.clogLevel = math.max(0, math.min(100, readFloat(cKey .. "#level", 0) or 0))
                spec.cloggingSystem.clogState = math.max(0, math.min(3, readInt(cKey .. "#state", 0) or 0))
                spec.cloggingSystem.clogCause = math.max(0, math.min(5, readInt(cKey .. "#cause", 0) or 0))
                RH_Combine.syncCloggingData(self, spec)
                break
            end
        end
    end

    return true
end
