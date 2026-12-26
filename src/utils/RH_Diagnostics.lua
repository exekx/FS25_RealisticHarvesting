-- EN: Diagnostic tool for monitoring and troubleshooting harvest telemetry, gate checks, and tracker state.
--     Provides:
--       1. Live draggable in-game diagnostic overlay window (console: 'rhmDiag' / 'rhmUI')
--       2. Periodic & on-demand telemetry logging to BOTH log.txt AND persistent session file:
--          modSettings/FS25_RealisticHarvesting/rhm_diag_session.txt
-- UA: Діагностичний інструмент для моніторингу та діагностики телеметрії збору врожаю, умов роботи жатки та трекера.
--     Надає:
--       1. Живе перетягуване вікно діагностики поверх гри (консоль: 'rhmDiag' / 'rhmUI')
--       2. Періодичне та миттєве збереження знімків у log.txt ТА в окремий файл:
--          modSettings/FS25_RealisticHarvesting/rhm_diag_session.txt

RHM_DiagnosticTool = RHM_DiagnosticTool or {}
RH_Diagnostics = RHM_DiagnosticTool

RHM_DiagnosticTool.isPeriodicLoggingEnabled = false
RHM_DiagnosticTool.logIntervalMs = 5000
RHM_DiagnosticTool.timer = 0

-- Live Overlay Window State
RHM_DiagnosticTool.isWindowOpen = false
RHM_DiagnosticTool.selectedIndex = nil
RHM_DiagnosticTool.winX = 0.55
RHM_DiagnosticTool.winY = 0.17
RHM_DiagnosticTool.winW = 0.440
RHM_DiagnosticTool.winH = 0.75
RHM_DiagnosticTool.isDragging = false
RHM_DiagnosticTool.dragStartX = 0
RHM_DiagnosticTool.dragStartY = 0
RHM_DiagnosticTool.dragInitX = 0
RHM_DiagnosticTool.dragInitY = 0
RHM_DiagnosticTool.dragMoved = false
RHM_DiagnosticTool.buttons = {}
RHM_DiagnosticTool.pixelOverlay = nil
RHM_DiagnosticTool.cachedHarvesters = {}
RHM_DiagnosticTool.cacheTimer = 999

-- Persistent Session File Buffer
RHM_DiagnosticTool.sessionSnapshots = {}
RHM_DiagnosticTool.maxSessionSnapshots = 200
RHM_DiagnosticTool.totalSavedCount = 0
RHM_DiagnosticTool.lastSaveStatus = ""

local CLOG_STATE_NAMES = RHM_DiagnosticTool.CLOG_STATE_NAMES
local CLOG_CAUSE_NAMES = RHM_DiagnosticTool.CLOG_CAUSE_NAMES
local CLOG_MODE_NAMES = RHM_DiagnosticTool.CLOG_MODE_NAMES
local MOTOR_DIFF_NAMES = RHM_DiagnosticTool.MOTOR_DIFF_NAMES
local LOSS_DIFF_NAMES = RHM_DiagnosticTool.LOSS_DIFF_NAMES
local CLOG_SENS_NAMES = RHM_DiagnosticTool.CLOG_SENS_NAMES
local CLOG_FACTORS_NAMES = RHM_DiagnosticTool.CLOG_FACTORS_NAMES
local AI_TUNING_NAMES = RHM_DiagnosticTool.AI_TUNING_NAMES

local function fmtBool(val)
    return val and "T" or "F"
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end
RHM_DiagnosticTool._fmtBool = fmtBool
RHM_DiagnosticTool._clamp = clamp

---EN: Resolves active player farm ID reliably across FS25 singleplayer and dedicated server
---UA: Надійно визначає ID активної ферми гравця в FS25 (синглплеєр та мультиплеєр)
function RHM_DiagnosticTool:getFarmId()
    if RHM_Api and RHM_Api.getActiveFarmId then
        return RHM_Api.getActiveFarmId()
    end
    return 1
end

function RHM_DiagnosticTool:getTracker()
    return g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
end

function RHM_DiagnosticTool:log(msg)
    print(string.format("Info: RHM_Diag: %s", tostring(msg)))
end

function RHM_DiagnosticTool:logWarning(msg)
    print(string.format("Warning: RHM_Diag: %s", tostring(msg)))
end

function RHM_DiagnosticTool:getSessionFilePath()
    if not getUserProfileAppPath then
        return nil
    end
    local userPath = getUserProfileAppPath()
    if not userPath then
        return nil
    end

    local modSettingsPath = userPath .. "modSettings"
    local rhmPath = modSettingsPath .. "/FS25_RealisticHarvesting"

    if createFolder then
        if not fileExists(modSettingsPath) then
            createFolder(modSettingsPath)
        end
        if not fileExists(rhmPath) then
            createFolder(rhmPath)
        end
    end

    return rhmPath .. "/rhm_diag_session.txt"
end

function RHM_DiagnosticTool:getGameTimestampStr()
    local env = g_currentMission and g_currentMission.environment
    if env then
        local day = env.currentDay or 1
        local dayTime = env.dayTime or 0
        local totalMin = math.floor(dayTime / 60000)
        local hour = math.floor(totalMin / 60) % 24
        local min = totalMin % 60
        local sec = math.floor((dayTime % 60000) / 1000)
        return string.format("Day %d %02d:%02d:%02d | t=%.1fs", day, hour, min, sec, (g_time or 0) * 0.001)
    end
    return string.format("t=%.1fs", (g_time or 0) * 0.001)
end

function RHM_DiagnosticTool:flushSessionFile()
    local path = self:getSessionFilePath()
    if not path or not createFile or not fileWrite then
        return false
    end

    local file = createFile(path, FileAccess.WRITE)
    if file == nil or file == 0 then
        return false
    end

    local header = string.format(
        "=== FS25_RealisticHarvesting Diagnostic Session (v%s) | Snapshots: %d ===\n" ..
        "File: %s\n\n",
        tostring(RHM_Api and RHM_Api.VERSION or "1.6.6.0-beta-4"),
        #self.sessionSnapshots,
        path
    )
    fileWrite(file, header)

    for i = 1, #self.sessionSnapshots do
        fileWrite(file, self.sessionSnapshots[i])
        fileWrite(file, "\n")
    end

    delete(file)
    self.lastSaveStatus = string.format("Saved %d snaps -> rhm_diag_session.txt", #self.sessionSnapshots)
    return true
end

function RHM_DiagnosticTool:appendLinesToSession(lines)
    if not lines or #lines == 0 then
        return
    end
    local block = string.format("[%s]\n%s\n", self:getGameTimestampStr(), table.concat(lines, "\n"))
    table.insert(self.sessionSnapshots, block)
    if #self.sessionSnapshots > self.maxSessionSnapshots then
        table.remove(self.sessionSnapshots, 1)
    end
    self.totalSavedCount = (self.totalSavedCount or 0) + 1
    self:flushSessionFile()
end

function RHM_DiagnosticTool:clearSessionFile()
    self.sessionSnapshots = {}
    self.totalSavedCount = 0
    self:flushSessionFile()
    self.lastSaveStatus = "Cleared rhm_diag_session.txt"
    print("Info: RHM_Diag: Session diagnostic file cleared: " .. tostring(self:getSessionFilePath()))
end

local function formatParamReadout(machineType, paramName, pctVal)
    local val = tonumber(pctVal) or 50
    if paramName == "targetEngineLoad" then
        return string.format("LoadTgt=%d%%", val)
    end
    if RHM_UnitConverter and RHM_UnitConverter.percentToPhysical and RHM_UnitConverter.getPhysicalRange then
        local phys = RHM_UnitConverter.percentToPhysical(paramName, val, machineType)
        local range = RHM_UnitConverter.getPhysicalRange(paramName, machineType)
        if phys ~= nil and range ~= nil then
            if range.unit == "RPM" then
                return string.format("%s=%.0fRPM(%d%%)", paramName, phys, val)
            elseif range.unit and range.unit ~= "" then
                return string.format("%s=%.1f%s(%d%%)", paramName, phys, tostring(range.unit), val)
            end
        end
    end
    return string.format("%s=%d%%", paramName, val)
end
RHM_DiagnosticTool._formatParamReadout = formatParamReadout

function RHM_DiagnosticTool:collectHarvesters()
    local vehicles = (g_currentMission and g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles)
        or (g_currentMission and g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.getVehicles and g_currentMission.vehicleSystem:getVehicles())
        or (g_currentMission and g_currentMission.vehicles)
        or {}

    local farmId = self:getFarmId()
    local tracker = self:getTracker()
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings

    local list = {}
    for _, veh in pairs(vehicles) do
        if type(veh) == "table" and veh.spec_rhm_Combine then
            local spec = veh.spec_rhm_Combine
            local calc = spec.loadCalculator
            local mem = spec.combineMemory
            local carrier = (rhm_Combine and rhm_Combine.getMotorizedCarrier and rhm_Combine.getMotorizedCarrier(veh)) or veh
            local rootVeh = (veh.getRootVehicle and veh:getRootVehicle()) or veh.rootVehicle or carrier

            local isEntered = (veh.getIsEntered and veh:getIsEntered() == true)
                or (carrier ~= nil and carrier ~= veh and carrier.getIsEntered and carrier:getIsEntered() == true)
                or (rootVeh ~= nil and rootVeh ~= veh and rootVeh.getIsEntered and rootVeh:getIsEntered() == true)

            local isAI = (rhm_Combine and rhm_Combine.isAiWorkerActive and rhm_Combine.isAiWorkerActive(veh))
                or (veh.getIsAIActive and veh:getIsAIActive() == true)
                or (carrier ~= nil and carrier ~= veh and carrier.getIsAIActive and carrier:getIsAIActive() == true)
                or false

            local isMotorStarted = (veh.getIsMotorStarted and veh:getIsMotorStarted() == true)
                or (carrier ~= nil and carrier.getIsMotorStarted and carrier:getIsMotorStarted() == true)
                or false

            local combineOn = (veh.getIsTurnedOn and veh:getIsTurnedOn() == true)
                or (veh.spec_combine and veh.spec_combine.isThreshing == true)
                or false
            local isThreshing = (veh.spec_combine and veh.spec_combine.isThreshing == true) or false

            local isReversing = (rhm_Combine and rhm_Combine.getIsVehicleReversing and rhm_Combine.getIsVehicleReversing(veh)) or false
            local isHelperTurning = (rhm_Combine and rhm_Combine.getIsHelperTurning and rhm_Combine.getIsHelperTurning(veh)) or false
            local cutterWorking = (rhm_Combine and rhm_Combine.getIsCutterWorking and rhm_Combine.getIsCutterWorking(veh)) or false

            local cutterWidth = 0
            local cutterLowered = false
            local cutterTurnedOn = false
            local cutterFolded = false
            local foldAnimTimeStr = "--"
            local cutterNames = {}

            local cutters = (rhm_Combine and rhm_Combine.getAllAttachedCutters and rhm_Combine.getAllAttachedCutters(veh))
                or (veh.spec_combine and veh.spec_combine.attachedCutters)
            if cutters then
                for cutter, _ in pairs(cutters) do
                    if type(cutter) == "table" then
                        local cName = (cutter.getFullName and cutter:getFullName()) or (cutter.getName and cutter:getName()) or "Cutter"
                        table.insert(cutterNames, cName)

                        if cutter.getWorkingWidth then
                            cutterWidth = math.max(cutterWidth, cutter:getWorkingWidth() or 0)
                        elseif cutter.spec_cutter and cutter.spec_cutter.workingWidth then
                            cutterWidth = math.max(cutterWidth, cutter.spec_cutter.workingWidth or 0)
                        end

                        if rhm_Combine and rhm_Combine.getIsCutterLowered then
                            if rhm_Combine.getIsCutterLowered(veh, cutter) then
                                cutterLowered = true
                            end
                        elseif cutter.getIsLowered and cutter:getIsLowered(true) then
                            cutterLowered = true
                        end

                        if cutter.getIsTurnedOn and cutter:getIsTurnedOn() == true then
                            cutterTurnedOn = true
                        end

                        if rhm_Combine and rhm_Combine.isCutterFoldedForTransit then
                            if rhm_Combine.isCutterFoldedForTransit(veh, cutter) then
                                cutterFolded = true
                            end
                        elseif cutter.spec_foldable then
                            if (cutter.getIsUnfolded and not cutter:getIsUnfolded()) or (cutter.getIsFolded and cutter:getIsFolded()) then
                                cutterFolded = true
                            end
                        end

                        if cutter.spec_foldable then
                            local fTime = (cutter.getFoldAnimTime and cutter:getFoldAnimTime()) or cutter.spec_foldable.foldAnimTime
                            if type(fTime) == "number" then
                                foldAnimTimeStr = string.format("%.3f", fTime)
                            end
                        end
                    end
                end
            end

            if cutterWidth == 0 and RHM_Api and RHM_Api.getWorkingWidth then
                cutterWidth = RHM_Api.getWorkingWidth(veh) or 0
            end
            if cutterWidth == 0 and calc and calc.lastHeaderWidth then
                cutterWidth = calc.lastHeaderWidth
            end

            local speedKmh = (veh.getLastSpeed and veh:getLastSpeed()) or 0
            if speedKmh < 0.1 and carrier and carrier ~= veh and carrier.getLastSpeed then
                speedKmh = carrier:getLastSpeed() or 0
            end

            local machineType = (mem and mem.machineType) or spec.machineType or "grain"
            local threshingType = spec.threshingType or "grain"
            local clogLvl = (spec.cloggingSystem and spec.cloggingSystem.clogLevel) or (spec.data and spec.data.clogLevel) or 0
            local cState = (spec.cloggingSystem and spec.cloggingSystem.clogState) or (spec.data and spec.data.clogState) or 0
            local cCause = (spec.cloggingSystem and spec.cloggingSystem.clogCause) or (spec.data and spec.data.clogCause) or 0
            local isClogRev = (spec.data and spec.data.isClogReversing == true) or (spec.cloggingSystem and spec.cloggingSystem.isPlayerReversing == true)

            local engineLoad = (spec.data and spec.data.load) or (calc and calc:getEngineLoad()) or 0
            local tph = (spec.data and spec.data.tonPerHour) or (calc and calc:getTonPerHour()) or 0.0
            local lph = (spec.data and spec.data.litersPerHour) or (calc and calc.getLitersPerHour and calc:getLitersPerHour()) or 0.0
            local haph = (spec.data and spec.data.hectaresPerHour) or (calc and calc.getHectaresPerHour and calc:getHectaresPerHour()) or 0.0
            local moisture = (spec.data and spec.data.moisture) or (calc and calc.currentMoisture) or 0

            local fruitIdx = (veh.spec_combine and veh.spec_combine.lastValidInputFruitType) or 0
            local fillIdx = spec.lastFillType or 0
            local fruitDesc = (fruitIdx > 0 and g_fruitTypeManager and g_fruitTypeManager.getFruitTypeByIndex) and g_fruitTypeManager:getFruitTypeByIndex(fruitIdx) or nil
            local fillDesc = (fillIdx > 0 and g_fillTypeManager and g_fillTypeManager.getFillTypeByIndex) and g_fillTypeManager:getFillTypeByIndex(fillIdx) or nil
            local fruitName = (fruitDesc and fruitDesc.name) or "--"
            local fillName = (fillDesc and fillDesc.name) or "--"
            local currentCrop = (calc and calc.currentCrop) or (mem and mem.currentCrop) or "--"

            local eSpec = (calc and calc.lastSpecificEnergy) or 0
            if eSpec <= 0 and calc and calc.getCropSpecificEnergy and (fruitIdx > 0 or fillIdx > 0) then
                eSpec = calc:getCropSpecificEnergy(fruitIdx, fillIdx, machineType, calc.isPickup, calc.isForageCutter) or 0
            end
            local actualYield = (calc and calc.currentYield) or 0
            local yRef = (calc and calc.lastYRef) or 0
            if yRef <= 0 and fruitDesc and calc then
                local lpsqm = (fruitDesc.harvest and fruitDesc.harvest.literPerSqm) or fruitDesc.literPerSqm or 0
                local dens = (RHM_UnitConverter and RHM_UnitConverter.getCropDensityKgPerLiter
                    and RHM_UnitConverter.getCropDensityKgPerLiter((fillDesc and fillDesc.index) or currentCrop))
                    or (fillDesc and fillDesc.massPerLiter and (fillDesc.massPerLiter * 1000.0))
                    or 0.75
                if lpsqm > 0 then
                    yRef = lpsqm * 10.0 * dens * 1.15
                end
            end

            local mLimit = (spec.data and spec.data.moistureLimit) or 14.0
            if (not mLimit or mLimit <= 0) and RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit then
                mLimit = RHM_MoistureAdapter.getCropMoistureLimit(currentCrop, fillIdx, machineType, spec.data and spec.data.isPickup) or 14.0
            end
            local mMode = (spec.data and spec.data.moistureMode) or ((machineType == "root") and "soil" or "grain")
            local mMinDry = (spec.data and spec.data.moistureMinDry) or 0.0
            local drynessIndex = (spec.data and spec.data.drynessIndex) or 0.0
            local soilFrost = (spec.data and spec.data.soilFrost) or 0.0
            local ambientTempC = (spec.data and spec.data.ambientTempC) or 18.0
            local strawWetPct = (spec.data and spec.data.strawWetnessPct) or 0
            local soilMoistPct = (spec.data and spec.data.soilMoisturePct) or 18.0
            local moistTrend = (spec.data and spec.data.moistureTrend) or 0
            local microTag = (spec.data and spec.data.microTag) or "flat"
            local moistSrc = (spec.data and spec.data.moistureSource) or "rhm"
            local mMult = 1.0
            local wetReliefPct = 0.0
            local tier = spec.packageLevel or 1
            if moisture > mLimit and machineType ~= "forage" then
                local penPerPct = (machineType == "root") and 0.015 or 0.020
                if tier >= 4 then
                    penPerPct = penPerPct * 0.50
                end
                mMult = 1.0 + (moisture - mLimit) * penPerPct
                if calc then
                    local miscalibNorm = math.min(1.0, ((calc.settingsClogRisk or 0) * 1.15) + ((calc.settingsLoss or 0) / 14.0))
                    wetReliefPct = math.max(0.0, 1.0 - miscalibNorm) * 92.0
                end
            end

            local subDiag = (mem and mem.getSubsystemDiagnostics and mem:getSubsystemDiagnostics(currentCrop)) or nil
            local lossBreakdown = (veh.isServer and calc and calc.getLossBreakdown and calc:getLossBreakdown()) or nil
            local sys = spec.cloggingSystem
            local weather = g_currentMission and g_currentMission.environment and g_currentMission.environment.weather
            local isRaining = (weather and weather.getIsRaining
                and (not RHM_MoistureSystem or not RHM_MoistureSystem.isNativeWeatherReady or RHM_MoistureSystem.isNativeWeatherReady(weather))
                and weather:getIsRaining() == true) or false
            local powerBoostPct = (settings and settings.getPowerBoost and settings:getPowerBoost()) or 0
            local lossMult = (settings and settings.getLossMultiplier and settings:getLossMultiplier()) or 1.0
            local clogSensIdx = (settings and settings.clogSensitivity) or 2
            local clogFactorsIdx = (settings and settings.clogFactors) or 2
            local clogAutoSlow = (not settings) or (settings.clogAutoSlowdown ~= false)
            local clogSpeedMult = (sys and sys.getSpeedMultiplier and sys:getSpeedMultiplier(isAI, clogAutoSlow)) or 1.0

            local motorLim = nil
            if carrier and carrier.spec_motorized and carrier.spec_motorized.motor and carrier.spec_motorized.motor.getSpeedLimit then
                motorLim = carrier.spec_motorized.motor:getSpeedLimit()
            end
            local govTraceLines = {}
            if calc and calc.getGovTraceLines then
                calc:getGovTraceLines(govTraceLines, 6)
            end

            local mSpec = carrier and carrier.spec_motorized
            local safeFuelLh = (mSpec and mSpec.lastFuelUsage) or 0
            if safeFuelLh > 600.0 then
                local dispFuel = (mSpec and mSpec.lastFuelUsageDisplay) or 0
                safeFuelLh = (dispFuel <= 600.0) and dispFuel or 0
            end
            if safeFuelLh <= 0.001 and spec and spec.data and (spec.data.fuelUsageLh or 0) > 0 then
                safeFuelLh = spec.data.fuelUsageLh
            end

            local item = {
                vehicle = veh,
                carrier = carrier,
                spec = spec,
                calc = calc,
                mem = mem,
                name = (veh.getFullName and veh:getFullName()) or (veh.getName and veh:getName()) or "Harvester",
                carrierName = (carrier and carrier ~= veh and ((carrier.getFullName and carrier:getFullName()) or (carrier.getName and carrier:getName()))) or nil,
                machineType = machineType,
                threshingType = threshingType,
                tier = tier,
                profileName = (mem and mem.currentProfile) or (mem and mem.aiTunedCrop and ("AI:" .. tostring(mem.aiTunedCrop))) or "Manual",
                isCalibrated = (mem and mem.isCalibrated == true),
                isEntered = isEntered,
                isAI = isAI,
                isMotorStarted = isMotorStarted,
                combineOn = combineOn,
                isThreshing = isThreshing,
                isReversing = isReversing,
                isHelperTurning = isHelperTurning,
                cutterWorking = cutterWorking,
                cutterWidth = cutterWidth,
                cutterLowered = cutterLowered,
                cutterTurnedOn = cutterTurnedOn,
                cutterFolded = cutterFolded,
                foldAnimTimeStr = foldAnimTimeStr,
                cutterNames = table.concat(cutterNames, "+"),
                isActivelyHarvesting = spec.isActivelyHarvesting == true,
                timeSinceCut = spec._rhmTimeSinceLastHarvest or 0,
                harvActiveSec = (calc and calc.harvestActiveTime and (calc.harvestActiveTime * 0.001)) or 0,
                rawFlowKgS = (calc and calc.rawAvgMass) or 0,
                avgMassKgS = (calc and calc.currentAvgMass) or 0,
                steadyMassKgS = (calc and calc.steadyFieldMass) or 0,
                underloadTimer = (calc and calc.underloadTimer) or 0,
                kCrop = (calc and calc.cropPowerSlope) or 0,
                vEq = (calc and calc.lastVEquilibrium) or 0,
                isEntryPhase = (calc and (calc.harvestActiveTime or 0) < 2800) or false,
                isPickup = (calc and calc.isPickup == true) or false,
                isForageCutter = (calc and calc.isForageCutter == true) or false,
                currentCrop = currentCrop,
                fruitName = fruitName,
                fillName = fillName,
                fieldId = (spec.trip and spec.trip.fieldId) or spec._lastHarvestFieldId or spec._lastDetectedFieldId or 0,
                isContract = (RHM_HarvestTracker and RHM_HarvestTracker.isContractField
                    and RHM_HarvestTracker.isContractField((spec.trip and spec.trip.fieldId) or spec._lastHarvestFieldId or 0, farmId)) or false,
                speedKmh = speedKmh,
                speedLimit = (spec.data and spec.data.recommendedSpeed) or (calc and calc.speedLimit) or 0,
                calcLimit = (calc and calc.speedLimit) or 0,
                motorLim = motorLim,
                smoothedLim = spec._rhmSmoothedMotorLimit,
                genLimit = (calc and calc.genuineSpeedLimit and calc.genuineSpeedLimit > 0 and calc.genuineSpeedLimit) or 0,
                engineLoad = engineLoad,
                targetLoadPct = (mem and mem.currentSettings and mem.currentSettings.targetEngineLoad) or 90,
                fuelUsageLh = safeFuelLh,
                effHp = (spec.data and spec.data.effectiveHp) or (calc and calc.lastEffectiveHp) or (calc and calc:getEnginePowerHp(veh)) or 0,
                diffMode = MOTOR_DIFF_NAMES[(settings and settings.difficultyMotor) or 2] or "Normal",
                lossDiffMode = LOSS_DIFF_NAMES[(settings and settings.difficultyLoss) or 2] or "Normal",
                govModeName = ((settings and settings.speedGovernorMode) == 2) and "TierBased" or "Predictive",
                govAction = (calc and calc.lastGovAction) or "IDLE",
                lookStatus = (calc and calc.lastLookAheadStatus) or "OFF",
                lookCrop = (calc and calc.lastLookAheadCrop) or "--",
                vPred = (calc and calc.lastVPredicted) or 0,
                entrySpd = (calc and calc.entryStartSpeed) or 0,
                entryPeakLoad = (calc and calc.entryPeakLoadPct) or 0,
                entryPeakT = (calc and calc.entryPeakTimeSec) or 0,
                govTraceLines = govTraceLines,
                powerBoostPct = powerBoostPct,
                lossMult = lossMult,
                enableSpeedLimit = (not settings or settings.enableSpeedLimit ~= false),
                enableCropLoss = (not settings or settings.enableCropLoss ~= false),
                enableWearLoss = (not settings or settings.enableWearLoss ~= false),
                enableSlopeLoss = (not settings or settings.enableSlopeLoss ~= false),
                enableWeedLoad = (not settings or settings.enableWeedLoad ~= false),
                enableMoisture = (not settings or settings.enableMoisture ~= false),
                enableIndepLaunch = (settings and settings.enableIndependentLaunch == true) or false,
                aiTuningName = AI_TUNING_NAMES[(settings and settings.aiHelperTuning) or 1] or "KeepPlayer",
                pTotal = (calc and calc.lastPowerTotal) or 0,
                pBase = (calc and calc.lastPowerBase) or 0,
                pHeader = (calc and calc.lastPowerHeader) or 0,
                pProcess = (calc and calc.lastPowerProcess) or 0,
                pChopper = (calc and calc.lastPowerChopper) or 0,
                pSoil = (calc and calc.lastPowerSoil) or 0,
                pForageFeed = (calc and calc.lastPowerForageFeed) or 0,
                pForageDrum = (calc and calc.lastPowerForageDrum) or 0,
                pForageBlower = (calc and calc.lastPowerForageBlower) or 0,
                weedHdrBoostPct = ((calc and calc.lastWeedHeaderMult) and (calc.lastWeedHeaderMult - 1.0) * 100) or 0,
                weedDrumBoostPct = ((calc and calc.lastWeedDrumMult) and (calc.lastWeedDrumMult - 1.0) * 100) or 0,
                wetSoilBoostPct = ((calc and calc.lastWetSoilMult) and (calc.lastWetSoilMult - 1.0) * 100) or 0,
                clogDragPct = ((calc and calc.lastClogDragMult) and (calc.lastClogDragMult - 1.0) * 100) or 0,
                rotorExtraPct = ((calc and calc.lastRotorOverRevMult) and (calc.lastRotorOverRevMult - 1.0) * 100) or 0,
                clogLossPct = (calc and calc.lastClogLossPct) or 0,
                eSpec = eSpec,
                actualYield = actualYield,
                yRef = yRef,
                tph = tph,
                lph = lph,
                haph = haph,
                moisture = moisture,
                mLimit = mLimit,
                mMinDry = mMinDry,
                drynessIndex = drynessIndex,
                soilFrost = soilFrost,
                ambientTempC = ambientTempC,
                mMode = mMode,
                strawWetPct = strawWetPct,
                soilMoistPct = soilMoistPct,
                moistTrend = moistTrend,
                microTag = microTag,
                moistSrc = moistSrc,
                strawHdrBoostPct = ((calc and calc.lastStrawHeaderMult) and (calc.lastStrawHeaderMult - 1.0) * 100) or 0,
                strawChopBoostPct = ((calc and calc.lastStrawChopperMult) and (calc.lastStrawChopperMult - 1.0) * 100) or 0,
                mMult = (calc and calc.lastMoistureFactor) or mMult,
                wetReliefPct = wetReliefPct,
                isRaining = isRaining,
                weedPct = ((spec.data and spec.data.weedRatio) or (spec.currentWeedRatio or 0)) * 100,
                rawWeedPct = (spec.rawWeedRatio or 0) * 100,
                slopeAngle = (calc and calc.smoothedSlopeAngle) or (spec.data and spec.data.slopeAngle) or 0,
                slopeRoll = (calc and calc.smoothedBodyRollDeg) or 0,
                slopePitch = (calc and calc.smoothedBodyPitchDeg) or 0,
                terrainSlope = (calc and calc.smoothedTerrainSlopeDeg) or 0,
                slopeLeveling = (calc and calc.isSlopeLevelingActive == true) or false,
                slopeSrc = (calc and calc.slopeBodySource) or "root",
                cutterDmg = ((calc and calc.lastCutterDamage) or (spec.data and spec.data.cutterDamage) or 0) * 100,
                combineDmg = ((calc and calc.lastCombineDamage) or (spec.data and spec.data.combineDamage) or 0) * 100,
                cutterWearLoss = (calc and calc.cutterWearLoss) or (spec.data and spec.data.cutterWearLoss) or 0,
                combineWearLoss = (calc and calc.combineWearLoss) or (spec.data and spec.data.combineWearLoss) or 0,
                isSwath = (veh.spec_combine and veh.spec_combine.isSwathActive == true),
                effPct = ((calc and calc.settingsEfficiency) or 1.0) * 100,
                setLossVal = (calc and calc.settingsLoss) or 0,
                clogRisk = (calc and calc.settingsClogRisk) or (mem and mem.settingsClogRisk) or 0,
                sepStatus = (subDiag and subDiag.sepStatus) or "N/A",
                sepSeverity = (subDiag and subDiag.sepSeverity) or 0,
                clnStatus = (subDiag and subDiag.clnStatus) or "N/A",
                clnSeverity = (subDiag and subDiag.clnSeverity) or 0,
                clogLevel = clogLvl,
                clogState = cState,
                clogCause = cCause,
                isClogRev = isClogRev,
                clogModeName = CLOG_MODE_NAMES[(settings and settings.cloggingMode) or 2] or "REVERSE",
                clogSensName = CLOG_SENS_NAMES[clogSensIdx] or "Std(1.0x)",
                clogFactorsName = CLOG_FACTORS_NAMES[clogFactorsIdx] or "AllFactors",
                clogAutoSlow = clogAutoSlow,
                clogSpeedMult = clogSpeedMult,
                clogReingestCD = (sys and sys.reingestCooldownTimer) or 0,
                clogRevProg = 0,
                clogManProg = ((sys and sys.manualClearProgress) or 0) * 100,
                totalLossPct = (spec.data and spec.data.cropLoss) or 0,
                lossBioL = (spec.trip and spec.trip.lostLiters) or 0,
                lossBreakdown = lossBreakdown,
                trip = spec.trip,
                tracker = tracker,
                farmId = farmId
            }

            item.blockedReason = self:buildGateBlockedReason(item)
            table.insert(list, item)
        end
    end

    return list
end

function RHM_DiagnosticTool:buildGateBlockedReason(c)
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local reasons = {}
    if settings and settings.difficultyMotor == 1 then
        table.insert(reasons, "ArcadeMotorMode")
    end
    if c.clogLevel >= 100.0 then
        table.insert(reasons, "ClogBlocked(100%)")
    end
    if c.isReversing then
        table.insert(reasons, "Reversing")
    end
    if c.isHelperTurning then
        table.insert(reasons, "HelperTurning")
    end
    if not c.combineOn then
        table.insert(reasons, "CombineOff")
    end
    if c.cutterFolded then
        table.insert(reasons, string.format("Folded(anim=%s)", c.foldAnimTimeStr))
    end
    if not c.cutterTurnedOn then
        table.insert(reasons, "CutterOff")
    end
    if not c.cutterLowered then
        table.insert(reasons, "CutterRaised")
    end
    if not c.cutterWorking then
        table.insert(reasons, "CutterWorking=F")
    end
    if (tonumber(c.speedKmh) or 0) < 0.5 then
        table.insert(reasons, "Speed<0.5km/h")
    end
    if #reasons == 0 and (c.tph or 0) < 0.05 and (tonumber(c.engineLoad) or 0) < 1.0 then
        table.insert(reasons, "NoCropFlowInWorkArea")
    end

    if #reasons > 0 then
        return table.concat(reasons, ", ")
    end
    return nil
end

function RHM_DiagnosticTool:formatHarvesterLines(idx, c, outLines)
    local v = c.vehicle
    local mem = c.mem
    local driver = c.isEntered and "PLAYER" or (c.isAI and "AI-WORKER" or (c.isMotorStarted and "RUNNING" or "IDLE"))
    local carrierText = c.carrierName and ("Carrier=" .. tostring(c.carrierName)) or "SelfPropelled"

    -- 1. Identity
    table.insert(outLines, string.format("Info: RHM_Diag: -> [%d] %s | %s | Type=%s/%s | Tier=%d | Driver=%s (Seated=%s) | Profile=%s | Calib=%s",
        idx, tostring(c.name), carrierText, tostring(c.machineType), tostring(c.threshingType),
        tonumber(c.tier) or 1, driver, fmtBool(c.isEntered), tostring(c.profileName), fmtBool(c.isCalibrated)))

    -- 2. Gates
    table.insert(outLines, string.format(
        "Info: RHM_Diag:    [GATE] CombOn=%s | Thresh=%s | CutWork=%s | Lower=%s | CutOn=%s | Folded=%s(t=%s) | "
        .. "Rev=%s | HelperTurn=%s | ActHarv=%s | SinceCut=%.2fs | ActTime=%.1fs | RawFlow=%.2f kg/s",
        fmtBool(c.combineOn), fmtBool(c.isThreshing), fmtBool(c.cutterWorking), fmtBool(c.cutterLowered),
        fmtBool(c.cutterTurnedOn), fmtBool(c.cutterFolded), c.foldAnimTimeStr, fmtBool(c.isReversing),
        fmtBool(c.isHelperTurning), fmtBool(c.isActivelyHarvesting), c.timeSinceCut, c.harvActiveSec, c.rawFlowKgS))

    if c.blockedReason and ((tonumber(c.engineLoad) or 0) <= 0.5 or not c.cutterWorking) then
        table.insert(outLines, string.format("Info: RHM_Diag:    [GATE DIAG] BLOCKED_BY: %s", c.blockedReason))
    end

    -- 3. Field & Crop
    local headerLabel = (c.cutterNames ~= "" and c.cutterNames) or "Header"
    local contractText = c.isContract and "CONTRACT" or "OWNED"
    table.insert(outLines, string.format(
        "Info: RHM_Diag:    Field & Crop: Field=%d (%s) | Crop=%s (Fruit=%s, Fill=%s) | %s %.1fm [%s, %s] | "
        .. "E_spec=%.2f HP/(t/h) | Yield=%.1f t/ha (yRef=%.1f) | Flow=%.1f t/h (%.0f L/h, %.2f ha/h)",
        tonumber(c.fieldId) or 0, contractText, tostring(c.currentCrop), tostring(c.fruitName), tostring(c.fillName),
        headerLabel, tonumber(c.cutterWidth) or 0, c.cutterLowered and "DOWN" or "UP", c.cutterTurnedOn and "ON" or "OFF",
        tonumber(c.eSpec) or 0, tonumber(c.actualYield) or 0, tonumber(c.yRef) or 0,
        tonumber(c.tph) or 0, tonumber(c.lph) or 0, tonumber(c.haph) or 0))

    -- 4. Engine & Power Balance & Governor Internals
    if v.isServer then
        table.insert(outLines, string.format(
            "Info: RHM_Diag:    Engine & Speed: Speed=%.1f km/h (Limit=%.1f, Vanilla=%.1f, vEq=%.1f) | "
            .. "Load=%.0f%% (Tgt=%d%%) | Fuel=%.1f L/h | Power=%.0f HP (%s, Boost=+%d%%)",
            tonumber(c.speedKmh) or 0, tonumber(c.speedLimit) or 0, tonumber(c.genLimit) or 0, tonumber(c.vEq) or 0,
            tonumber(c.engineLoad) or 0, tonumber(c.targetLoadPct) or 90,
            tonumber(c.fuelUsageLh) or 0, tonumber(c.effHp) or 0, c.diffMode, tonumber(c.powerBoostPct) or 0))
        local forageExtra = ""
        if c.machineType == "forage" then
            forageExtra = string.format(" [Forage: Feed=%.1f | Drum=%.1f | Blower=%.1f]",
                tonumber(c.pForageFeed) or 0, tonumber(c.pForageDrum) or 0, tonumber(c.pForageBlower) or 0)
        end
        table.insert(outLines, string.format("Info: RHM_Diag:    Power Balance: Total=%.1f HP [Base=%.1f | Header=%.1f | Thresh=%.1f | Chopper=%.1f | Soil=%.1f]%s",
            tonumber(c.pTotal) or 0, tonumber(c.pBase) or 0, tonumber(c.pHeader) or 0,
            tonumber(c.pProcess) or 0, tonumber(c.pChopper) or 0, tonumber(c.pSoil) or 0, forageExtra))
        local motStr = (c.motorLim == nil and "--") or (c.motorLim == math.huge and "INF") or string.format("%.1f", tonumber(c.motorLim) or 0)
        local smthStr = (c.smoothedLim == nil and "--") or string.format("%.1f", tonumber(c.smoothedLim) or 0)
        table.insert(outLines, string.format(
            "Info: RHM_Diag:    Governor: Mode=%s | Act=%s | Look=%s(%s->%.1f) | CalcLim=%.1f | SmthLim=%s | "
            .. "MotLim=%s | Entry=%.1fkm/h->Peak=%.0f%%@%.1fs | EntryPhase=%s | AvgMass=%.2f kg/s | SteadyMass=%.2f kg/s | UnderloadT=%.1fs | kCrop=%.2f",
            c.govModeName or "Predictive", tostring(c.govAction or "IDLE"), tostring(c.lookStatus or "OFF"), tostring(c.lookCrop or "--"),
            tonumber(c.vPred) or 0, tonumber(c.calcLimit) or 0, smthStr, motStr,
            tonumber(c.entrySpd) or 0, tonumber(c.entryPeakLoad) or 0, tonumber(c.entryPeakT) or 0,
            fmtBool(c.isEntryPhase), tonumber(c.avgMassKgS) or 0, tonumber(c.steadyMassKgS) or 0,
            (tonumber(c.underloadTimer) or 0) * 0.001, tonumber(c.kCrop) or 0))
        if c.govTraceLines and #c.govTraceLines > 0 then
            table.insert(outLines, "Info: RHM_Diag:    [GOV TRACE] " .. table.concat(c.govTraceLines, "  ||  "))
        end
    else
        table.insert(outLines, string.format("Info: RHM_Diag:    Client Telemetry: Speed=%.1f km/h (Limit=%.1f) | Load=%.0f%% | Power=%.0f HP",
            tonumber(c.speedKmh) or 0, tonumber(c.speedLimit) or 0, tonumber(c.engineLoad) or 0, tonumber(c.effHp) or 0))
    end

    -- 5. Conditions, Weeds & Wear Breakdown
    table.insert(outLines, string.format(
        "Info: RHM_Diag:    Conditions: Moisture=%.1f%% [%s/%s] (Win=%.1f-%.1f%%, Mult=%.2fx, WetRelief=%.0f%%, "
        .. "Trend=%+.2f%%/h, Tag=%s, Rain=%s, Temp=%.1fC, Dry=%.2f, Frost=%.2f) | "
        .. "Straw=%.0f%% (Hdr+%.0f%% Chop+%.0f%%) | Soil=%.1f%% (Drag+%.1f%%) | Slope=%.1f deg (R:%.1f P:%.1f | Grd:%.1f%s, src=%s)",
        tonumber(c.moisture) or 0, tostring(c.mMode or "grain"), tostring(c.moistSrc or "rhm"),
        tonumber(c.mMinDry) or 0, tonumber(c.mLimit) or 14, c.mMult, c.wetReliefPct, tonumber(c.moistTrend) or 0, tostring(c.microTag or "flat"),
        fmtBool(c.isRaining), tonumber(c.ambientTempC) or 18.0, tonumber(c.drynessIndex) or 0.0, tonumber(c.soilFrost) or 0.0,
        tonumber(c.strawWetPct) or 0, tonumber(c.strawHdrBoostPct) or 0, tonumber(c.strawChopBoostPct) or 0,
        tonumber(c.soilMoistPct) or 18, tonumber(c.wetSoilBoostPct) or 0,
        tonumber(c.slopeAngle) or 0, tonumber(c.slopeRoll) or 0, tonumber(c.slopePitch) or 0,
        tonumber(c.terrainSlope) or 0, c.slopeLeveling and " AL" or "", tostring(c.slopeSrc or "root")))
    table.insert(outLines, string.format(
        "Info: RHM_Diag:    Weeds & Wear: Weeds=%.1f%% (Raw=%.1f%%, WeedLoad=%s, HdrDrag=+%.1f%%, "
        .. "DrumDrag=+%.1f%%) | Wear=[Cut:%.0f%% (Loss %.2f%%), Comb:%.0f%% (Loss %.2f%%)]",
        tonumber(c.weedPct) or 0, tonumber(c.rawWeedPct) or 0, fmtBool(c.enableWeedLoad),
        tonumber(c.weedHdrBoostPct) or 0, tonumber(c.weedDrumBoostPct) or 0,
        tonumber(c.cutterDmg) or 0, tonumber(c.cutterWearLoss) or 0,
        tonumber(c.combineDmg) or 0, tonumber(c.combineWearLoss) or 0))

    -- 6. Calibration
    local curSet = mem and mem.currentSettings
    local paramParts = {}
    if curSet and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getParamsForMachineType then
        local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(c.machineType)
        for _, pName in ipairs(activeParams) do
            table.insert(paramParts, formatParamReadout(c.machineType, pName, curSet[pName]))
        end
    end
    local strawMode = c.isSwath and "SWATH" or "CHOPPER"
    table.insert(outLines, string.format("Info: RHM_Diag:    Calibration: %s | Straw=%s | Eff=%.0f%% | SetLoss=%.2f%% | ClogRisk=%.2f | SEP=[%s] | CLN=[%s]",
        (#paramParts > 0 and table.concat(paramParts, " | ") or "Default"),
        strawMode, c.effPct, c.setLossVal, c.clogRisk, tostring(c.sepStatus), tostring(c.clnStatus)))

    -- 7. Clogging (Full State, Config & Timers)
    table.insert(outLines, string.format("Info: RHM_Diag:    Clogging: Level=%.1f%% | State=%s(%d) | Cause=%s(%d) | Drag=+%.1f%% | ClogLoss=+%.2f%% | SpdMult=%.2fx | Rev=%s(%.0f%%) | ManClr=%.0f%%",
        tonumber(c.clogLevel) or 0, CLOG_STATE_NAMES[c.clogState] or "UNK", c.clogState,
        CLOG_CAUSE_NAMES[c.clogCause] or "UNK", c.clogCause, tonumber(c.clogDragPct) or 0, tonumber(c.clogLossPct) or 0,
        tonumber(c.clogSpeedMult) or 1, fmtBool(c.isClogRev), tonumber(c.clogRevProg) or 0,
        tonumber(c.clogManProg) or 0))
    table.insert(outLines, string.format("Info: RHM_Diag:    Clog Config/Timers: Mode=%s | Sens=%s | Factors=%s | AI=Immune | AutoSlow=%s | ReingestCD=%.1fs",
        c.clogModeName, c.clogSensName, c.clogFactorsName,
        fmtBool(c.clogAutoSlow),
        tonumber(c.clogReingestCD) or 0))

    -- 8. Loss Breakdown & Server Settings Summary
    if c.lossBreakdown then
        local lb = c.lossBreakdown
        table.insert(outLines, string.format(
            "Info: RHM_Diag:    Loss Breakdown: Total=%.2f%% (%.1f L) | [Speed=%.2f%% (incl ClogLoss=%.2f%%) | "
            .. "Settings=%.2f%% | Moisture=%.2f%% | Wear=%.2f%% | Slope=%.2f%%]",
            tonumber(c.totalLossPct) or 0, tonumber(c.lossBioL) or 0,
            tonumber(lb.speedPct) or 0, tonumber(c.clogLossPct) or 0, tonumber(lb.settingsPct) or 0,
            tonumber(lb.moisturePct) or 0, tonumber(lb.wearPct) or 0, tonumber(lb.slopePct) or 0))
    end
    table.insert(outLines, string.format("Info: RHM_Diag:    Settings Flags: Loss=%s(%.2fx) | SpdLim=%s | CropLoss=%s | WearLoss=%s | SlopeLoss=%s | Moist=%s | Indep=%s | AITune=%s",
        c.lossDiffMode, tonumber(c.lossMult) or 1, fmtBool(c.enableSpeedLimit), fmtBool(c.enableCropLoss),
        fmtBool(c.enableWearLoss), fmtBool(c.enableSlopeLoss), fmtBool(c.enableMoisture),
        fmtBool(c.enableIndepLaunch), c.aiTuningName))

    -- 9. Machine Trip
    if c.trip then
        local t = c.trip
        local tMass = (t.harvestedMassKg and t.harvestedMassKg > 0) and (t.harvestedMassKg * 0.001) or 0
        local yieldTha = (t.harvestedAreaHa and t.harvestedAreaHa > 0.001) and (tMass / t.harvestedAreaHa) or 0
        local rank = t.efficiencyRank or "A"
        local masterId = (c.tracker and c.tracker.getMasterFieldId and c.tracker:getMasterFieldId(c.farmId, t.fieldId)) or t.fieldId
        local clusterInfo = ""
        if c.tracker and c.tracker.getClusterMembers then
            local members = c.tracker:getClusterMembers(c.farmId, masterId)
            if #members > 1 then
                clusterInfo = string.format(" [Cluster:%s]", table.concat(members, ","))
            end
        end
        table.insert(outLines, string.format("Info: RHM_Diag:    Machine Trip: Field=%d%s | Harv=%.0f L (%.2f t) | Area=%.2f ha | AvgYield=%.1f t/ha | Fuel=%.1f L | Dur=%.0f s | Rank=%s | Active=%s",
            tonumber(masterId) or 0, clusterInfo, tonumber(t.harvestedLiters) or 0, tonumber(tMass) or 0,
            tonumber(t.harvestedAreaHa) or 0, tonumber(yieldTha) or 0, tonumber(t.fuelUsedL) or 0,
            tonumber(t.sessionDuration) or 0, tostring(rank), fmtBool(t.isActive)))
    end
end

function RHM_DiagnosticTool:printSnapshot(includeAllYard, saveToSessionFile, focusedOnly)
    if not g_currentMission then
        print("Warning: RHM_Diag: No active mission loaded.")
        return
    end

    local farmId = self:getFarmId()
    local tracker = self:getTracker()
    local currentYear = (g_currentMission.environment and g_currentMission.environment.currentYear) or 1
    local harvesters = self:collectHarvesters()

    if #harvesters == 0 then
        print(string.format("Info: RHM_Diag: [IDLE MONITOR] Season %d | Farm %d | No harvesters found on map", tonumber(currentYear) or 1, tonumber(farmId) or 1))
        return
    end

    local activeList = {}
    local parkedCounts = {}
    local parkedTotal = 0

    if focusedOnly and not includeAllYard then
        local targetData, targetIdx = self:resolveTargetHarvester(harvesters)
        if targetData ~= nil and targetIdx > 0 then
            table.insert(activeList, { idx = targetIdx, data = targetData })
        end
    else
        for idx, c in ipairs(harvesters) do
            local isUnattendedIdle = (not c.isEntered) and (not c.isAI) and (not c.combineOn) and (not c.cutterTurnedOn)
                and ((tonumber(c.speedKmh) or 0) < 0.5) and ((c.clogLevel or 0) < 15.0) and ((c.clogState or 0) == 0)
            local isActiveUnit = (not isUnattendedIdle) and (
                c.isEntered
                or c.isAI
                or c.isMotorStarted
                or c.combineOn
                or c.cutterTurnedOn
                or c.cutterWorking
                or c.isActivelyHarvesting
                or c.clogLevel > 0.5
                or (tonumber(c.speedKmh) or 0) >= 0.5
                or (c.tph or 0) >= 0.05
            )

            if includeAllYard or isActiveUnit then
                table.insert(activeList, { idx = idx, data = c })
            else
                parkedTotal = parkedTotal + 1
                parkedCounts[c.name] = (parkedCounts[c.name] or 0) + 1
            end
        end
    end

    if #activeList == 0 then
        print(string.format("Info: RHM_Diag: [IDLE MONITOR] Season %d | Farm %d | %d Harvesters parked/idle (use 'rhmSnap all' to inspect yard)",
            tonumber(currentYear) or 1, tonumber(farmId) or 1, #harvesters))
        return
    end

    local lines = {}
    table.insert(lines, "================================================================================")
    if focusedOnly and not includeAllYard then
        local focusedIdx = activeList[1] and activeList[1].idx or 1
        table.insert(lines, string.format("Info: RHM_Diag: [FOCUSED SNAPSHOT v%s | Season %d | Farm %d | Vehicle=%d/%d]",
            tostring(RHM_Api and RHM_Api.VERSION or "1.6.6.0-beta-4"), tonumber(currentYear) or 1, tonumber(farmId) or 1, focusedIdx, #harvesters))
    else
        table.insert(lines, string.format("Info: RHM_Diag: [TELEMETRY SNAPSHOT v%s | Season %d | Farm %d | Active=%d | Total=%d]",
            tostring(RHM_Api and RHM_Api.VERSION or "1.6.6.0-beta-4"), tonumber(currentYear) or 1, tonumber(farmId) or 1, #activeList, #harvesters))
    end
    table.insert(lines, "================================================================================")

    for _, item in ipairs(activeList) do
        self:formatHarvesterLines(item.idx, item.data, lines)
    end

    if (not focusedOnly) and parkedTotal > 0 then
        local summary = {}
        for mName, cnt in pairs(parkedCounts) do
            table.insert(summary, string.format("%dx %s", cnt, tostring(mName)))
        end
        table.sort(summary)
        table.insert(lines, string.format("Info: RHM_Diag:    Parked/Idle Yard Harvesters (%d): [%s]", parkedTotal, table.concat(summary, ", ")))
    end

    local farm = tracker and tracker:getFarmData(farmId)
    if farm and farm.fieldStats then
        local focusedFieldId = (focusedOnly and activeList[1] and activeList[1].data and tonumber(activeList[1].data.fieldId)) or nil
        local fCount = 0
        for fId, fStat in pairs(farm.fieldStats) do
            local allowField = (not focusedOnly) or (focusedFieldId ~= nil and focusedFieldId > 0 and tonumber(fId) == focusedFieldId)
            if allowField and fStat.lastYear == currentYear and ((fStat.harvestedLiters or 0) > 0 or (fStat.harvestedAreaHa or 0) > 0) then
                if fCount == 0 then
                    table.insert(lines, "Info: RHM_Diag: --- Farm Field Cumulative Stats (Season " .. tostring(currentYear) .. ") ---")
                end
                fCount = fCount + 1
                local fMass = (fStat.harvestedMassKg and fStat.harvestedMassKg > 0) and (fStat.harvestedMassKg * 0.001) or 0
                local fYield = (fStat.harvestedAreaHa and fStat.harvestedAreaHa > 0.001) and (fMass / fStat.harvestedAreaHa) or 0
                local cName = fStat.lastCropName or fStat.lastCrop or "--"
                local ops = fStat.operationsCount or 1

                table.insert(lines, string.format("Info: RHM_Diag:    Field %d Cumulative: Crop=%s | Harv=%.0f L (%.2f t) | Area=%.2f ha | Yield=%.1f t/ha | Fuel=%.1f L | Ops=%d",
                    tonumber(fId) or 0, tostring(cName), tonumber(fStat.harvestedLiters) or 0, tonumber(fMass) or 0,
                    tonumber(fStat.harvestedAreaHa) or 0, tonumber(fYield) or 0, tonumber(fStat.fuelUsedL) or 0, tonumber(ops) or 1))
            end
        end
    end

    table.insert(lines, "================================================================================")

    for _, ln in ipairs(lines) do
        print(ln)
    end

    if saveToSessionFile ~= false then
        self:appendLinesToSession(lines)
    end
end

-- ============================================================================
-- CONSOLE COMMANDS & MISSION LIFECYCLE HOOKS
-- ============================================================================

function RHM_DiagnosticTool:consoleDumpState()
    local lines = {}
    table.insert(lines, "================================================================================")
    table.insert(lines, "Info: RHM_Diag: [DIAGNOSTIC STATE DUMP - START]")
    table.insert(lines, "================================================================================")

    local currentYear = (g_currentMission and g_currentMission.environment and g_currentMission.environment.currentYear) or 1
    table.insert(lines, string.format("Info: RHM_Diag: Current Environment Year: %d", currentYear))

    local tracker = self:getTracker()
    if tracker then
        local farmId = self:getFarmId()
        table.insert(lines, string.format("Info: RHM_Diag: Current Player Farm ID: %d", farmId))
        local farm = tracker:getFarmData(farmId)
        if farm then
            local cTrip = farm.currentTrip
            if cTrip then
                table.insert(lines, string.format("Info: RHM_Diag: [Current Trip] Field: %d | Crop: %s | Harv: %.1f L | Area: %.2f ha | Active: %s | Contract: %s",
                    cTrip.fieldId or 0, tostring(cTrip.cropName), cTrip.harvestedLiters or 0,
                    cTrip.harvestedAreaHa or 0, tostring(cTrip.isActive), tostring(cTrip.isContract)))
            end
            if farm.combineTrips then
                local cCount = 0
                for mKey, mTr in pairs(farm.combineTrips) do
                    cCount = cCount + 1
                    table.insert(lines, string.format("Info: RHM_Diag:   CombineTrip[%d] %s | Field: %d | Crop: %s | Harv: %.1f L | Area: %.2f ha | Active: %s",
                        cCount, tostring(mKey), mTr.fieldId or 0, tostring(mTr.cropName),
                        mTr.harvestedLiters or 0, mTr.harvestedAreaHa or 0, tostring(mTr.isActive)))
                end
            end
            if farm.fieldStats then
                for fId, fStat in pairs(farm.fieldStats) do
                    table.insert(lines, string.format("Info: RHM_Diag:   FieldStat %d: Crop: %s | Year: %s | Harv: %.1f L (%.2f t) | Area: %.2f ha | Fuel: %.1f L | Ops: %d",
                        fId, tostring(fStat.lastCrop or fStat.lastCropName), tostring(fStat.lastYear),
                        fStat.harvestedLiters or 0, (fStat.harvestedMassKg or 0) * 0.001,
                        fStat.harvestedAreaHa or 0, fStat.fuelUsedL or 0, fStat.operationsCount or 0))
                end
            end
        end
    end

    for _, ln in ipairs(lines) do
        print(ln)
    end
    self:appendLinesToSession(lines)
    self:printSnapshot(true, true)
    print("Info: RHM_Diag: [DIAGNOSTIC STATE DUMP - END] Saved to: " .. tostring(self:getSessionFilePath()))
end

function RHM_DiagnosticTool:consoleClearHistory()
    local isServer = (g_server ~= nil) or (g_currentMission ~= nil and g_currentMission.getIsServer ~= nil and g_currentMission:getIsServer())
    if not isServer then
        print("Warning: RHM_Diag: rhmClearHistory can only be executed on the server/host.")
        return
    end
    local tracker = self:getTracker()
    if not tracker then
        print("Warning: RHM_Diag: HarvestTracker singleton not found!")
        return
    end

    local farmId = self:getFarmId()
    if farmId == nil or farmId <= 0 then
        print("Warning: RHM_Diag: No active farm selected for rhmClearHistory.")
        return
    end
    local farm = tracker:getFarmData(farmId)
    if farm then
        farm.currentTrip = {
            fieldId = 0, cropName = "--", fillTypeIndex = FillType.UNKNOWN,
            harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
            lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0,
            avgSpeedSum = 0, avgSpeedCount = 0, avgLoadSum = 0, avgLoadCount = 0,
            qualityImpSum = 0, qualityCrkSum = 0, qualityVolL = 0, qualityWetExSum = 0,
            efficiencyRank = "A", isActive = false, isContract = false,
            reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
        }
        farm.combineTrips = {}
        farm.fieldStats = {}
        farm.seasonHistory = {}
        farm.yearlyStats = {}
        farm.fleetStats = {}
        if tracker.markDataDirty then
            tracker:markDataDirty()
        else
            tracker.isDirty = true
        end
        print(string.format("Info: RHM_Diag: All harvest history data for Farm ID %d successfully CLEARED!", tonumber(farmId) or 1))
    end
end

function RHM_DiagnosticTool:consoleToggleWindow()
    if g_currentMission == nil or not g_currentMission.getIsClient or not g_currentMission:getIsClient() then
        print("Info: RHM_Diag: Diagnostic overlay window is client-only.")
        return
    end
    self.isWindowOpen = not self.isWindowOpen
    if self.isWindowOpen then
        self.cacheTimer = 999
        self.cachedHarvesters = self:collectHarvesters()
    else
        self.isDragging = false
    end
    local msg = string.format("RHM Diagnostic Window: %s", self.isWindowOpen and "OPEN" or "CLOSED")
    print("Info: RHM_Diag: " .. msg)
    if g_currentMission and g_currentMission.showBlinkingWarning then
        g_currentMission:showBlinkingWarning(msg, 2000)
    end
end

function RHM_DiagnosticTool:consoleSelectHarvester(idxArg)
    local idx = tonumber(idxArg)
    if idx and idx >= 1 then
        self.selectedIndex = math.floor(idx)
        print("Info: RHM_Diag: Diagnostic window locked to harvester index #" .. tostring(self.selectedIndex))
    else
        self.selectedIndex = nil
        print("Info: RHM_Diag: Diagnostic window set to AUTO-FOLLOW active harvester")
    end
end

function RHM_DiagnosticTool:consoleTogglePeriodicLogging(intervalSecArg, focusedOnly)
    local sec = tonumber(intervalSecArg)
    if sec and sec >= 1 and sec <= 60 then
        self.logIntervalMs = sec * 1000
        self.isPeriodicLoggingEnabled = true
    else
        self.isPeriodicLoggingEnabled = not self.isPeriodicLoggingEnabled
    end
    if self.isPeriodicLoggingEnabled then
        self.recordFocusedOnly = (focusedOnly == true) or (self.isWindowOpen == true)
    else
        self.recordFocusedOnly = false
    end
    self.timer = self.logIntervalMs
    local path = self:getSessionFilePath() or "modSettings/FS25_RealisticHarvesting/rhm_diag_session.txt"
    local msg = string.format("RHM Telemetry Recording: %s (%.1fs) -> %s",
        self.isPeriodicLoggingEnabled and "ON" or "OFF", self.logIntervalMs * 0.001, path)
    print("Info: RHM_Diag: " .. msg)
    if g_currentMission and g_currentMission.showBlinkingWarning then
        g_currentMission:showBlinkingWarning(
            string.format("RHM Recording: %s (%.0fs)", self.isPeriodicLoggingEnabled and "ON" or "OFF", self.logIntervalMs * 0.001),
            2500
        )
    end
end

function RHM_DiagnosticTool:consoleSnap(arg)
    local includeAll = (arg ~= nil and string.lower(tostring(arg)) == "all")
    self:printSnapshot(includeAll, true)
    print("Info: RHM_Diag: Snapshot appended to " .. tostring(self:getSessionFilePath()))
end

function RHM_DiagnosticTool:consoleTogglePerf(intervalSecArg)
    local sec = tonumber(intervalSecArg)
    if sec and sec >= 1 and sec <= 60 then
        self.perfIntervalMs = sec * 1000
        self.isPerfEnabled = true
    else
        self.isPerfEnabled = not self.isPerfEnabled
    end
    self:resetPerfCounters()
    if not self.isPerfEnabled then
        self.lastPerfSummary = ""
    else
        self.lastPerfSummary = string.format("PERF sampling (%.0fs window)...", self.perfIntervalMs * 0.001)
    end
    local path = self:getSessionFilePath() or "modSettings/FS25_RealisticHarvesting/rhm_diag_session.txt"
    local msg = string.format("RHM Perf Profiler: %s (%.1fs) -> log.txt & %s",
        self.isPerfEnabled and "ON" or "OFF", self.perfIntervalMs * 0.001, path)
    print("Info: RHM_Diag: " .. msg)
    if g_currentMission and g_currentMission.showBlinkingWarning then
        g_currentMission:showBlinkingWarning(
            string.format("RHM Perf: %s (%.0fs)", self.isPerfEnabled and "ON" or "OFF", self.perfIntervalMs * 0.001),
            2500
        )
    end
end

function RHM_DiagnosticTool:consoleClearSessionFile()
    self:clearSessionFile()
end

function RHM_DiagnosticTool:update(dt)
    -- Refresh live UI cache at 5 Hz when diagnostic window is open
    if self.isWindowOpen then
        self.cacheTimer = (self.cacheTimer or 0) + (dt or 0)
        if self.cacheTimer >= 200 then
            self.cacheTimer = 0
            self.cachedHarvesters = self:collectHarvesters()
        end
    end

    if self.isPerfEnabled then
        local frameDt = dt or 0
        self.perfTimer = self.perfTimer + frameDt
        self.perfFrames = self.perfFrames + 1
        self.perfFrameDtSum = self.perfFrameDtSum + frameDt
        if frameDt > self.perfMaxFrameDt then
            self.perfMaxFrameDt = frameDt
        end
        if self.perfTimer >= self.perfIntervalMs then
            self:flushPerfReport()
        end
    end

    if not self.isPeriodicLoggingEnabled then
        return
    end

    self.timer = (self.timer or 0) + (dt or 0)
    if self.timer < self.logIntervalMs then
        return
    end
    self.timer = 0

    self:printSnapshot(false, true, (self.recordFocusedOnly == true) or (self.isWindowOpen == true))
end

function RHM_DiagnosticTool:delete()
    if self.pixelOverlay ~= nil then
        self.pixelOverlay:delete()
        self.pixelOverlay = nil
    end
    if removeConsoleCommand then
        for _, cmd in ipairs({
            "rhmDiag", "rhmUI", "rhmDiagSelect", "rhmDiagClearFile",
            "rhmDump", "rhmClearHistory", "rhmLogToggle", "rhmSnap", "rhmPerf"
        }) do
            removeConsoleCommand(cmd)
        end
    end
    self.isWindowOpen = false
    self.isDragging = false
    self.isPeriodicLoggingEnabled = false
    self.isPerfEnabled = false
    self.cachedHarvesters = {}
    self.buttons = {}
end

function RHM_DiagnosticTool:logFieldsRender(seasonYear, rows, totalArea, totalMassT, totalMargin, topCropName, bestYieldField)
    if not self.isPeriodicLoggingEnabled then
        return
    end
    print(string.format("Info: RHM_Diag: [GUI RENDER] Season %d | %d rows rendered | Total Area: %.2f ha | Clean Harv: %.1f t | Net Margin: +EUR %.0f | Top Crop: %s | Best Yield: %s",
        tonumber(seasonYear) or 0, rows and #rows or 0, tonumber(totalArea) or 0, tonumber(totalMassT) or 0,
        tonumber(totalMargin) or 0, tostring(topCropName or "--"), tostring(bestYieldField or "--")))
end

function RHM_DiagnosticTool:init()
    if addConsoleCommand then
        addConsoleCommand("rhmDiag", "Toggles live in-game RHM Diagnostic Window (no pause)", "consoleToggleWindow", self)
        addConsoleCommand("rhmUI", "Alias for rhmDiag: toggles live RHM Diagnostic Window", "consoleToggleWindow", self)
        addConsoleCommand("rhmDiagSelect", "Selects harvester index for diagnostic window (empty = auto)", "consoleSelectHarvester", self)
        addConsoleCommand("rhmDiagClearFile", "Clears saved rhm_diag_session.txt file", "consoleClearSessionFile", self)
        addConsoleCommand("rhmDump", "Prints full RHM harvest tracker & fleet state into log.txt + session file", "consoleDumpState", self)
        addConsoleCommand("rhmClearHistory", "Clears all RHM harvest history for current farm", "consoleClearHistory", self)
        addConsoleCommand("rhmLogToggle", "Toggles periodic telemetry recording [intervalSec] -> log.txt & rhm_diag_session.txt", "consoleTogglePeriodicLogging", self)
        addConsoleCommand("rhmSnap", "Prints & saves immediate telemetry snapshot ['all' includes yard]", "consoleSnap", self)
        addConsoleCommand("rhmPerf", "Toggles lightweight CPU/FPS/MP network profiler [intervalSec]", "consoleTogglePerf", self)
        print("Info: RHM_Diag: Commands registered: rhmDiag, rhmUI, rhmPerf, rhmDiagSelect, rhmDiagClearFile, rhmLogToggle, rhmSnap, rhmDump, rhmClearHistory")
    end
end
