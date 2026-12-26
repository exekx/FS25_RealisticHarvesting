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

RHM_DiagnosticTool = {}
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

-- Lightweight Zero-Allocation Performance Profiler (console: 'rhmPerf')
RHM_DiagnosticTool.isPerfEnabled = false
RHM_DiagnosticTool.perfIntervalMs = 5000
RHM_DiagnosticTool.perfTimer = 0
RHM_DiagnosticTool.perfFrames = 0
RHM_DiagnosticTool.perfFrameDtSum = 0
RHM_DiagnosticTool.perfMaxFrameDt = 0
RHM_DiagnosticTool.lastPerfSummary = ""

local PERF_BUCKET_NAMES = {
    "mgrUpdate", "mgrDraw", "hudDraw", "diagDraw",
    "combineClient", "combineServer", "cutterTick",
    "loadCalc", "lookAhead", "trackerUpdate",
    "fieldScanner", "moistureMap", "moistureSys", "fieldsGui", "mapGui",
    "netRead", "netWrite"
}
local PERF_BUCKETS = {}
for _, name in ipairs(PERF_BUCKET_NAMES) do
    PERF_BUCKETS[name] = { totalMs = 0, maxMs = 0, calls = 0 }
end

local PERF_COUNTER_NAMES = {
    "actionVis", "dblSync", "sampleAttr", "dirtyRaise",
    "netReadPkts", "netWritePkts", "cutterScan", "weedSample", "nearbyScan"
}
local PERF_COUNTERS = {}
for _, name in ipairs(PERF_COUNTER_NAMES) do
    PERF_COUNTERS[name] = 0
end

function RHM_DiagnosticTool.perfSample(bucketName, elapsedMs)
    local b = PERF_BUCKETS[bucketName]
    if b ~= nil and elapsedMs ~= nil and elapsedMs >= 0 then
        b.totalMs = b.totalMs + elapsedMs
        b.calls = b.calls + 1
        if elapsedMs > b.maxMs then
            b.maxMs = elapsedMs
        end
    end
end

function RHM_DiagnosticTool.perfCount(counterName, delta)
    local cur = PERF_COUNTERS[counterName]
    if cur ~= nil then
        PERF_COUNTERS[counterName] = cur + (delta or 1)
    end
end

function RHM_DiagnosticTool:resetPerfCounters()
    self.perfTimer = 0
    self.perfFrames = 0
    self.perfFrameDtSum = 0
    self.perfMaxFrameDt = 0
    for _, name in ipairs(PERF_BUCKET_NAMES) do
        local b = PERF_BUCKETS[name]
        b.totalMs = 0
        b.maxMs = 0
        b.calls = 0
    end
    for _, name in ipairs(PERF_COUNTER_NAMES) do
        PERF_COUNTERS[name] = 0
    end
end

function RHM_DiagnosticTool:flushPerfReport()
    local elapsedSec = math.max(0.001, (self.perfTimer or 0) * 0.001)
    local frames = math.max(1, self.perfFrames or 1)
    local avgFPS = (self.perfFrameDtSum > 0) and (self.perfFrames * 1000.0 / self.perfFrameDtSum) or 0
    local minFPS = (self.perfMaxFrameDt > 0) and (1000.0 / self.perfMaxFrameDt) or 0
    local avgFrameMs = (self.perfFrameDtSum > 0) and (self.perfFrameDtSum / frames) or 16.67

    local isMp = g_currentMission and g_currentMission.missionDynamicInfo and g_currentMission.missionDynamicInfo.isMultiplayer
    local isSrv = g_currentMission and g_currentMission.getIsServer and g_currentMission:getIsServer()
    local isCli = g_currentMission and g_currentMission.getIsClient and g_currentMission:getIsClient()
    local roleTag = (isMp and (isSrv and (isCli and "HOST MP" or "DEDICATED SERVER") or "CLIENT MP")) or "SP"

    local totalCombines = 0
    local activeCombines = 0
    local vehicleList = (g_currentMission and g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles)
        or (g_currentMission and g_currentMission.vehicles)
    if vehicleList ~= nil then
        for _, v in ipairs(vehicleList) do
            local spec = v and v.spec_rhm_Combine
            if spec and spec.isRhmCombine == true then
                totalCombines = totalCombines + 1
                local isOn = (v.getIsTurnedOn and v:getIsTurnedOn()) or (v.spec_combine and v.spec_combine.isThreshing)
                if isOn or spec.isActivelyHarvesting or ((spec.data and spec.data.clogLevel or 0) > 0.1) then
                    activeCombines = activeCombines + 1
                end
            end
        end
    end

    local bMgrUpd = PERF_BUCKETS.mgrUpdate
    local bMgrDrw = PERF_BUCKETS.mgrDraw
    local bHudDrw = PERF_BUCKETS.hudDraw
    local bDiagDrw = PERF_BUCKETS.diagDraw
    local bCli = PERF_BUCKETS.combineClient
    local bSrv = PERF_BUCKETS.combineServer
    local bCut = PERF_BUCKETS.cutterTick
    local bLoad = PERF_BUCKETS.loadCalc
    local bLook = PERF_BUCKETS.lookAhead
    local bTrk = PERF_BUCKETS.trackerUpdate
    local bFScan = PERF_BUCKETS.fieldScanner
    local bMMap = PERF_BUCKETS.moistureMap
    local bMSys = PERF_BUCKETS.moistureSys
    local bFGui = PERF_BUCKETS.fieldsGui
    local bMGui = PERF_BUCKETS.mapGui
    local bNetR = PERF_BUCKETS.netRead
    local bNetW = PERF_BUCKETS.netWrite

    local rhmTotalMs = bMgrUpd.totalMs + bMgrDrw.totalMs + bHudDrw.totalMs + bCli.totalMs + bSrv.totalMs + bCut.totalMs + bNetR.totalMs + bNetW.totalMs + bFGui.totalMs + bMGui.totalMs
    local rhmFrameMs = rhmTotalMs / frames
    local rhmPct = (avgFrameMs > 0.01) and ((rhmFrameMs / avgFrameMs) * 100.0) or 0

    local l1 = string.format(
        "Info: RHM_Perf [%s | Combines:%d (active:%d) | Win:%.1fs] FPS: %.1f (min %.1f, maxFrame %.1fms) | RHM Total: %.2fms/f (%.1f%%)",
        roleTag, totalCombines, activeCombines, elapsedSec, avgFPS, minFPS, self.perfMaxFrameDt or 0, rhmFrameMs, rhmPct
    )
    local l2 = string.format(
        "Info: RHM_Perf   [Client/UI ms/f] MgrUpd:%.2f(pk %.2f) | MgrDrw:%.2f(pk %.2f) | HUD:%.2f(pk %.2f) | Diag:%.2f | CombCli:%.2f(%.0f/s,pk %.2f) | Cut:%.2f(%.0f/s)",
        bMgrUpd.totalMs / frames, bMgrUpd.maxMs,
        bMgrDrw.totalMs / frames, bMgrDrw.maxMs,
        bHudDrw.totalMs / frames, bHudDrw.maxMs,
        bDiagDrw.totalMs / frames,
        bCli.totalMs / frames, bCli.calls / elapsedSec, bCli.maxMs,
        bCut.totalMs / frames, bCut.calls / elapsedSec
    )
    local l3 = string.format(
        "Info: RHM_Perf   [Server/Sim ms/f] CombSrv:%.2f(%.0f/s,pk %.2f) | LoadCalc:%.2f(%.0f/s,pk %.2f) | LookAhead:%.2f(%.0f/s,pk %.2f) | Tracker:%.2f(%.0f/s)",
        bSrv.totalMs / frames, bSrv.calls / elapsedSec, bSrv.maxMs,
        bLoad.totalMs / frames, bLoad.calls / elapsedSec, bLoad.maxMs,
        bLook.totalMs / frames, bLook.calls / elapsedSec, bLook.maxMs,
        bTrk.totalMs / frames, bTrk.calls / elapsedSec
    )
    local l4 = string.format(
        "Info: RHM_Perf   [Net & Calls/s] NetRd:%.1f/s(%.2fms,pk %.2f) | NetWr:%.1f/s(%.2fms,pk %.2f) | "
        .. "ActVis:%.1f/s | DblSync:%.1f/s | SndAttr:%.1f/s | Dirty:%.1f/s | CutScan:%.1f/s | Weed:%.1f/s | Nearby:%.1f/s",
        PERF_COUNTERS.netReadPkts / elapsedSec, bNetR.totalMs / frames, bNetR.maxMs,
        PERF_COUNTERS.netWritePkts / elapsedSec, bNetW.totalMs / frames, bNetW.maxMs,
        PERF_COUNTERS.actionVis / elapsedSec,
        PERF_COUNTERS.dblSync / elapsedSec,
        PERF_COUNTERS.sampleAttr / elapsedSec,
        PERF_COUNTERS.dirtyRaise / elapsedSec,
        PERF_COUNTERS.cutterScan / elapsedSec,
        PERF_COUNTERS.weedSample / elapsedSec,
        PERF_COUNTERS.nearbyScan / elapsedSec
    )

    local l5 = string.format(
        "Info: RHM_Perf   [Scanner/Map/GUI ms/f] FieldScan:%.2f(pk %.2f) | MoistMap:%.2f(pk %.2f) | MoistSys:%.2f(pk %.2f) | FieldsGUI:%.2f(%.1f/s,pk %.2f) | MapGUI:%.2f(pk %.2f)",
        bFScan.totalMs / frames, bFScan.maxMs,
        bMMap.totalMs / frames, bMMap.maxMs,
        bMSys.totalMs / frames, bMSys.maxMs,
        bFGui.totalMs / frames, bFGui.calls / elapsedSec, bFGui.maxMs,
        bMGui.totalMs / frames, bMGui.maxMs
    )

    local diagHint = nil
    if (PERF_COUNTERS.actionVis / elapsedSec) > 5.0 then
        diagHint = string.format("Info: RHM_Perf   [DIAG] High InputBinding visibility churn (%.1f/s) -> check F1 prompt state caching.", PERF_COUNTERS.actionVis / elapsedSec)
    elseif (bHudDrw.totalMs / frames) > 1.5 or (bMgrDrw.totalMs / frames) > 1.5 then
        diagHint = "Info: RHM_Perf   [DIAG] Elevated UI/HUD draw time -> check RHM_DraggableHUD or diagnostic overlay rendering."
    elseif (bFScan.totalMs / frames) > 2.0 or (bMMap.totalMs / frames) > 2.0 then
        diagHint = "Info: RHM_Perf   [DIAG] Elevated FieldScanner/MoistureMap time -> check active map scan or bake budget."
    elseif (bFGui.totalMs / frames) > 1.5 or (bMGui.totalMs / frames) > 1.5 then
        diagHint = "Info: RHM_Perf   [DIAG] Elevated Shift+J menu time -> check Farm Fields or RH Map refresh rate."
    elseif (bCli.totalMs / frames) > 1.0 then
        diagHint = "Info: RHM_Perf   [DIAG] Elevated client combine tick -> check non-entered combine gating or dashboard sync."
    elseif (bLoad.totalMs / frames) > 1.5 or (bLook.totalMs / frames) > 1.0 then
        diagHint = "Info: RHM_Perf   [DIAG] Elevated server physics/density-map scan -> check LookAhead or weed sampling rate."
    elseif isCli and rhmFrameMs < 1.0 and avgFPS > 0 and avgFPS < 45 then
        diagHint = "Info: RHM_Perf   [DIAG] RHM Lua time is <1.0ms/frame despite low FPS -> check Net/Calls/s above or other mods/GPU."
    end

    print(l1)
    print(l2)
    print(l3)
    print(l4)
    print(l5)
    if diagHint then
        print(diagHint)
    end

    local outLines = { l1, l2, l3, l4, l5 }
    if diagHint then
        table.insert(outLines, diagHint)
    end
    self:appendLinesToSession(outLines)

    self.lastPerfSummary = string.format(
        "PERF %.0f FPS (min %.0f) | RHM %.2fms/f | Cli:%.2f HUD:%.2f Net:%.1f/s",
        avgFPS, minFPS, rhmFrameMs, bCli.totalMs / frames, bHudDrw.totalMs / frames,
        (PERF_COUNTERS.netReadPkts + PERF_COUNTERS.netWritePkts) / elapsedSec
    )

    self:resetPerfCounters()
end

local CLOG_STATE_NAMES = {
    [0] = "NORMAL",
    [1] = "WARNING",
    [2] = "SLIP_CLUTCH",
    [3] = "BLOCKED"
}

local CLOG_CAUSE_NAMES = {
    [0] = "NONE",
    [1] = "OVERLOAD",
    [2] = "MOISTURE",
    [3] = "WEEDS",
    [4] = "SETTINGS",
    [5] = "SURGE"
}

local CLOG_MODE_NAMES = {
    [1] = "OFF",
    [2] = "REVERSE",
    [3] = "REALISTIC"
}

local MOTOR_DIFF_NAMES = {
    [1] = "Arcade",
    [2] = "Normal",
    [3] = "Realistic"
}

local LOSS_DIFF_NAMES = {
    [1] = "Off",
    [2] = "Normal",
    [3] = "Realistic"
}

local CLOG_SENS_NAMES = {
    [1] = "Low(0.6x)",
    [2] = "Std(1.0x)",
    [3] = "High(1.5x)"
}

local CLOG_FACTORS_NAMES = {
    [1] = "OverloadOnly",
    [2] = "AllFactors"
}

local AI_TUNING_NAMES = {
    [1] = "KeepPlayer",
    [2] = "AlwaysAuto",
    [3] = "Disabled"
}

-- Color Palette for Live Diagnostic Overlay
local COL = {
    bgOuter      = { 0.015, 0.020, 0.028, 0.90 },
    bgHeader     = { 0.030, 0.045, 0.060, 0.96 },
    bgCard       = { 0.025, 0.034, 0.046, 0.85 },
    bgBar        = { 0.010, 0.014, 0.020, 0.95 },
    borderMain   = { 0.220, 0.340, 0.420, 0.95 },
    borderCard   = { 0.120, 0.180, 0.240, 0.90 },
    btnBg        = { 0.060, 0.085, 0.115, 0.95 },
    btnHover     = { 0.110, 0.170, 0.220, 0.98 },
    btnActive    = { 0.140, 0.380, 0.120, 0.95 },
    btnClose     = { 0.550, 0.120, 0.120, 0.95 },
    textWhite    = { 0.960, 0.970, 0.980, 1.00 },
    textMuted    = { 0.620, 0.680, 0.740, 1.00 },
    textCyan     = { 0.320, 0.820, 0.960, 1.00 },
    green        = { 0.480, 0.860, 0.180, 1.00 },
    greenBg      = { 0.080, 0.220, 0.050, 0.92 },
    yellow       = { 0.960, 0.740, 0.160, 1.00 },
    yellowBg     = { 0.260, 0.180, 0.030, 0.92 },
    red          = { 0.960, 0.280, 0.280, 1.00 },
    redBg        = { 0.280, 0.050, 0.050, 0.92 },
    pBase        = { 0.380, 0.560, 0.760, 1.00 },
    pHeader      = { 0.240, 0.780, 0.740, 1.00 },
    pProcess     = { 0.540, 0.840, 0.220, 1.00 },
    pChopper     = { 0.920, 0.680, 0.180, 1.00 },
    pSoil        = { 0.820, 0.420, 0.240, 1.00 }
}

local function fmtBool(val)
    return val and "T" or "F"
end

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

---EN: Resolves active player farm ID reliably across FS25 singleplayer and dedicated server
---UA: Надійно визначає ID активної ферми гравця в FS25 (синглплеєр та мультиплеєр)
function RHM_DiagnosticTool:getFarmId()
    if RHM_Api and RHM_Api.getActiveFarmId then
        return RHM_Api.getActiveFarmId()
    end
    return 1
end

function RHM_DiagnosticTool:getTracker()
    return (g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker) or g_realisticHarvestTracker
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
                govModeName = ((settings and settings.speedGovernorMode) == 3 and "Classic") or (((settings and settings.speedGovernorMode) == 2) and "TierBased" or "Predictive"),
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
                clogRevProg = ((sys and sys.reverseProgress) or 0) * 100,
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
-- LIVE DIAGNOSTIC OVERLAY WINDOW (CONSOLE: rhmDiag / rhmUI)
-- ============================================================================

function RHM_DiagnosticTool:ensureOverlay()
    if g_currentMission == nil or not g_currentMission.getIsClient or not g_currentMission:getIsClient() then
        return nil
    end
    if self.pixelOverlay == nil then
        self.pixelOverlay = Overlay.new("dataS/menu/base/graph_pixel.png", 0, 0, 1, 1)
        self.pixelOverlay:setUVs({0, 0, 0, 1, 1, 0, 1, 1})
    end
    return self.pixelOverlay
end

function RHM_DiagnosticTool:drawRect(x, y, w, h, color)
    local ov = self:ensureOverlay()
    if not ov or w <= 0 or h <= 0 then return end
    ov:setPosition(x, y)
    ov:setDimension(w, h)
    ov:setColor(color[1], color[2], color[3], color[4] or 1.0)
    ov:render()
end

function RHM_DiagnosticTool:drawBorderedBox(x, y, w, h, bgCol, brdCol, pxX, pxY)
    self:drawRect(x, y, w, h, bgCol)
    if brdCol then
        local bw = pxX or 0.001
        local bh = pxY or 0.0015
        self:drawRect(x, y + h - bh, w, bh, brdCol)
        self:drawRect(x, y, w, bh, brdCol)
        self:drawRect(x, y, bw, h, brdCol)
        self:drawRect(x + w - bw, y, bw, h, brdCol)
    end
end

function RHM_DiagnosticTool:drawProgressBar(x, y, w, h, ratio, fillCol, pxX, pxY)
    self:drawBorderedBox(x, y, w, h, COL.bgBar, COL.borderCard, pxX, pxY)
    local cl = clamp(ratio or 0, 0, 1)
    if cl > 0.005 then
        local padX = (pxX or 0.001)
        local padY = (pxY or 0.0015)
        self:drawRect(x + padX, y + padY, math.max(0, (w - padX * 2) * cl), math.max(0, h - padY * 2), fillCol)
    end
end

function RHM_DiagnosticTool:isPointIn(px, py, x, y, w, h)
    return px >= x and px <= (x + w) and py >= y and py <= (y + h)
end

function RHM_DiagnosticTool:addButton(id, x, y, w, h, label, bgCol, textCol, onClick)
    local cursorVis = g_inputBinding and g_inputBinding.getShowMouseCursor and g_inputBinding:getShowMouseCursor()
    local hovered = false
    if cursorVis and g_lastMousePosX and g_lastMousePosY then
        hovered = self:isPointIn(g_lastMousePosX, g_lastMousePosY, x, y, w, h)
    end
    local col = hovered and COL.btnHover or (bgCol or COL.btnBg)
    local pxX = math.max(g_pixelSizeX or (1 / 1920), 1 / 1920)
    local pxY = math.max(g_pixelSizeY or (1 / 1080), 1 / 1080)
    self:drawBorderedBox(x, y, w, h, col, COL.borderMain, pxX, pxY)

    local fh = h * 0.56
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(true)
    setTextColor((textCol or COL.textWhite)[1], (textCol or COL.textWhite)[2], (textCol or COL.textWhite)[3], (textCol or COL.textWhite)[4] or 1)
    renderText(x + w * 0.5, y + (h - fh * 0.72) * 0.5, fh, label)

    table.insert(self.buttons, { id = id, x = x, y = y, w = w, h = h, onClick = onClick })
end

function RHM_DiagnosticTool:drawBadge(x, y, w, h, label, isOk, isWarn)
    local bg = isWarn and COL.yellowBg or (isOk and COL.greenBg or COL.redBg)
    local fg = isWarn and COL.yellow or (isOk and COL.green or COL.red)
    local pxX = math.max(g_pixelSizeX or (1 / 1920), 1 / 1920)
    local pxY = math.max(g_pixelSizeY or (1 / 1080), 1 / 1080)
    self:drawBorderedBox(x, y, w, h, bg, fg, pxX, pxY)
    local fh = h * 0.58
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(true)
    setTextColor(fg[1], fg[2], fg[3], 1.0)
    renderText(x + w * 0.5, y + (h - fh * 0.72) * 0.5, fh, label)
end

function RHM_DiagnosticTool:resolveTargetHarvester(list)
    if not list or #list == 0 then
        return nil, 0
    end
    if self.selectedIndex ~= nil and list[self.selectedIndex] ~= nil then
        return list[self.selectedIndex], self.selectedIndex
    end
    for i, item in ipairs(list) do
        if item.isEntered then
            return item, i
        end
    end
    for i, item in ipairs(list) do
        if item.isActivelyHarvesting or item.cutterWorking or item.isAI or item.isMotorStarted then
            return item, i
        end
    end
    return list[1], 1
end

local function resetDiagTextState()
    setTextBold(false)
    setTextColor(1, 1, 1, 1)
    setTextAlignment(RenderText.ALIGN_LEFT)
    if setTextVerticalAlignment ~= nil and RenderText ~= nil and RenderText.VERTICAL_ALIGN_BASELINE ~= nil then
        setTextVerticalAlignment(RenderText.VERTICAL_ALIGN_BASELINE)
    end
    if setTextWrapWidth ~= nil then
        setTextWrapWidth(0)
    end
    if setTextLineHeightScale ~= nil and RenderText ~= nil and RenderText.DEFAULT_LINE_HEIGHT_SCALE ~= nil then
        setTextLineHeightScale(RenderText.DEFAULT_LINE_HEIGHT_SCALE)
    end
    if setTextLineBounds ~= nil then
        setTextLineBounds(0, 0)
    end
    if setTextFirstLineIndentation ~= nil then
        setTextFirstLineIndentation(0)
    end
    if setTextClipArea ~= nil then
        setTextClipArea(0, 0, 1, 1)
    end
end

function RHM_DiagnosticTool:draw()
    if not self.isWindowOpen or not g_currentMission then
        return
    end
    if g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible() then
        return
    end

    resetDiagTextState()

    local pxX = 1 / 1920
    local pxY = 1 / 1080
    local x, y, w, h = self.winX, self.winY, self.winW, self.winH

    self.buttons = {}

    -- Main Window Container
    self:drawBorderedBox(x, y, w, h, COL.bgOuter, COL.borderMain, pxX * 1.5, pxY * 1.5)

    local padX = 10 * pxX
    local headerH = 30 * pxY
    local footerH = 22 * pxY
    local topY = y + h

    -- 1. HEADER BAR
    local hdrY = topY - headerH
    self.headerRect = { x = x, y = hdrY, w = w, h = headerH }
    self:drawBorderedBox(x, hdrY, w, headerH, COL.bgHeader, COL.borderMain, pxX, pxY)

    local titleSize = 14 * pxY
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    local titleStr = string.format("RHM DIAGNOSTICS v%s", tostring(RHM_Api and RHM_Api.VERSION or "1.6.6.0-beta-4"))
    local titleX = x + padX
    local titleW = getTextWidth ~= nil and getTextWidth(titleSize, titleStr) or (#titleStr * titleSize * 0.55)
    renderText(titleX, hdrY + (headerH - titleSize * 0.72) * 0.5, titleSize, titleStr)

    local recStr = self.isPeriodicLoggingEnabled
        and string.format("[REC %.0fs]", self.logIntervalMs * 0.001)
        or "[LIVE]"
    local recCol = self.isPeriodicLoggingEnabled and COL.green or COL.textCyan
    setTextColor(recCol[1], recCol[2], recCol[3], 1)
    renderText(titleX + titleW + 10 * pxX, hdrY + (headerH - titleSize * 0.72) * 0.5, titleSize * 0.9, recStr)

    -- Header Buttons (Right-aligned)
    local list = self.cachedHarvesters or {}
    local cData, cIdx = self:resolveTargetHarvester(list)
    local btnH = 21 * pxY
    local btnY = hdrY + (headerH - btnH) * 0.5
    local curRight = x + w - padX

    local closeW = 26 * pxX
    curRight = curRight - closeW
    self:addButton("close", curRight, btnY, closeW, btnH, "X", COL.btnClose, COL.textWhite, function()
        self.isWindowOpen = false
    end)

    curRight = curRight - 6 * pxX
    local clrW = 40 * pxX
    curRight = curRight - clrW
    self:addButton("clr", curRight, btnY, clrW, btnH, "CLR", COL.btnBg, COL.yellow, function()
        self:clearSessionFile()
    end)

    curRight = curRight - 4 * pxX
    local snapW = 48 * pxX
    curRight = curRight - snapW
    self:addButton("snap", curRight, btnY, snapW, btnH, "SNAP", COL.btnBg, COL.textCyan, function()
        self:printSnapshot(false, true, true)
    end)

    curRight = curRight - 4 * pxX
    local recW = 46 * pxX
    curRight = curRight - recW
    self:addButton("rec", curRight, btnY, recW, btnH, "REC",
        self.isPeriodicLoggingEnabled and COL.btnActive or COL.btnBg,
        self.isPeriodicLoggingEnabled and COL.green or COL.textWhite,
        function()
            self:consoleTogglePeriodicLogging(nil, true)
        end)

    curRight = curRight - 4 * pxX
    local perfW = 50 * pxX
    curRight = curRight - perfW
    self:addButton("perf", curRight, btnY, perfW, btnH, "PERF",
        self.isPerfEnabled and COL.btnActive or COL.btnBg,
        self.isPerfEnabled and COL.green or COL.textWhite,
        function()
            self:consoleTogglePerf(nil)
        end)

    curRight = curRight - 6 * pxX
    local nextW = 24 * pxX
    curRight = curRight - nextW
    self:addButton("next", curRight, btnY, nextW, btnH, ">", COL.btnBg, COL.textWhite, function()
        if #list > 0 then
            local base = (cIdx > 0) and cIdx or 1
            self.selectedIndex = (base % #list) + 1
        end
    end)

    local idxLabelW = 42 * pxX
    curRight = curRight - idxLabelW
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(true)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(curRight + idxLabelW * 0.5, btnY + (btnH - 12 * pxY * 0.72) * 0.5, 12 * pxY,
        string.format("%d/%d", cIdx, #list))

    local prevW = 24 * pxX
    curRight = curRight - prevW
    self:addButton("prev", curRight, btnY, prevW, btnH, "<", COL.btnBg, COL.textWhite, function()
        if #list > 0 then
            local base = (cIdx > 0) and cIdx or 1
            self.selectedIndex = ((base - 2) % #list) + 1
        end
    end)

    -- 2. FOOTER BAR
    self:drawBorderedBox(x, y, w, footerH, COL.bgHeader, COL.borderCard, pxX, pxY)
    local footText = (self.isPerfEnabled and self.lastPerfSummary ~= "" and self.lastPerfSummary)
        or (self.lastSaveStatus ~= "" and self.lastSaveStatus)
        or "Console: rhmDiag | rhmPerf | rhmLogToggle | rhmSnap | rhmDump | MMB: Move"
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(false)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(x + padX, y + 5 * pxY, 10.5 * pxY, footText)

    -- If no harvester found
    if not cData then
        setTextAlignment(RenderText.ALIGN_CENTER)
        setTextBold(true)
        setTextColor(COL.yellow[1], COL.yellow[2], COL.yellow[3], 1)
        renderText(x + w * 0.5, y + h * 0.5, 15 * pxY, "No RHM harvesters detected on map.")
        resetDiagTextState()
        return
    end

    -- Body content geometry (top-down layout)
    local innerX = x + padX
    local innerW = w - padX * 2
    local curTop = hdrY - 6 * pxY
    local txtS = 11.5 * pxY
    local txtM = 12.5 * pxY

    -- IDENTITY STRIP
    local idH = 26 * pxY
    curTop = curTop - idH
    self:drawBorderedBox(innerX, curTop, innerW, idH, COL.bgCard, COL.borderCard, pxX, pxY)
    local driver = cData.isEntered and "PLAYER" or (cData.isAI and "AI" or (cData.isMotorStarted and "RUN" or "IDLE"))
    local carrierTxt = cData.carrierName and (" <- " .. tostring(cData.carrierName)) or ""
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textCyan[1], COL.textCyan[2], COL.textCyan[3], 1)
    renderText(innerX + 8 * pxX, curTop + 7 * pxY, txtM,
        string.format("%s%s", tostring(cData.name), carrierTxt))
    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(innerX + innerW - 8 * pxX, curTop + 7 * pxY, txtS,
        string.format("Type:%s | Tier %d | %s | Prof:%s | Calib:%s",
            tostring(cData.machineType), tonumber(cData.tier) or 1, driver, tostring(cData.profileName), fmtBool(cData.isCalibrated)))

    -- CARD 1: HARVEST GATES
    curTop = curTop - 6 * pxY
    local hasBlockBanner = (cData.blockedReason ~= nil and ((tonumber(cData.engineLoad) or 0) <= 0.5 or not cData.cutterWorking))
    local gateH = hasBlockBanner and (86 * pxY) or (66 * pxY)
    curTop = curTop - gateH
    self:drawBorderedBox(innerX, curTop, innerW, gateH, COL.bgCard, COL.borderCard, pxX, pxY)

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(innerX + 8 * pxX, curTop + gateH - 16 * pxY, txtS, "HARVEST GATES & INTAKE")
    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(innerX + innerW - 8 * pxX, curTop + gateH - 16 * pxY, txtS,
        string.format("SinceCut: %.2fs | ActTime: %.1fs | RawFlow: %.2f kg/s",
            cData.timeSinceCut, cData.harvActiveSec, cData.rawFlowKgS))

    local badgeRowY = curTop + gateH - 42 * pxY
    local badgeH = 20 * pxY
    local badgeGap = 4 * pxX
    local numBadges = 9
    local badgeW = (innerW - 16 * pxX - badgeGap * (numBadges - 1)) / numBadges
    local bx = innerX + 8 * pxX

    local gateBadges = {
        { label = "CombON",  ok = cData.combineOn },
        { label = "Thresh",  ok = cData.isThreshing },
        { label = "CutWork", ok = cData.cutterWorking },
        { label = "Lowered", ok = cData.cutterLowered },
        { label = "CutON",   ok = cData.cutterTurnedOn },
        { label = "Unfold",  ok = not cData.cutterFolded, warn = (cData.cutterFolded and cData.foldAnimTimeStr ~= "--") },
        { label = "Fwd",     ok = not cData.isReversing },
        { label = "NoTurn",  ok = not cData.isHelperTurning },
        { label = "ActHarv", ok = cData.isActivelyHarvesting }
    }
    for i, gb in ipairs(gateBadges) do
        self:drawBadge(bx + (i - 1) * (badgeW + badgeGap), badgeRowY, badgeW, badgeH, gb.label, gb.ok, gb.warn)
    end

    if hasBlockBanner then
        local banY = curTop + 6 * pxY
        local banH = 20 * pxY
        self:drawBorderedBox(innerX + 8 * pxX, banY, innerW - 16 * pxX, banH, COL.redBg, COL.red, pxX, pxY)
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextBold(true)
        setTextColor(COL.red[1], COL.red[2], COL.red[3], 1)
        renderText(innerX + 14 * pxX, banY + 4 * pxY, txtS,
            string.format("GATE BLOCKED BY: %s (foldAnim=%s)", tostring(cData.blockedReason), tostring(cData.foldAnimTimeStr)))
    else
        setTextAlignment(RenderText.ALIGN_LEFT)
        setTextBold(false)
        setTextColor(COL.green[1], COL.green[2], COL.green[3], 1)
        renderText(innerX + 8 * pxX, curTop + 6 * pxY, txtS,
            string.format("All active intake gates CLEAR | foldAnim=%s", tostring(cData.foldAnimTimeStr)))
    end

    -- CARD 2: ENGINE, SPEED & CROP PHYSICS (Split 2 Columns)
    curTop = curTop - 6 * pxY
    local physH = 148 * pxY
    curTop = curTop - physH
    local halfGap = 6 * pxX
    local halfW = (innerW - halfGap) * 0.5
    local leftX = innerX
    local rightX = innerX + halfW + halfGap

    -- Left Subcard: Engine & Power Balance
    self:drawBorderedBox(leftX, curTop, halfW, physH, COL.bgCard, COL.borderCard, pxX, pxY)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(leftX + 8 * pxX, curTop + physH - 16 * pxY, txtS, "ENGINE & POWER BALANCE")

    local loadRatio = (tonumber(cData.engineLoad) or 0) / 100.0
    local loadCol = loadRatio > 0.98 and COL.red or (loadRatio > 0.85 and COL.yellow or COL.green)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(leftX + 8 * pxX, curTop + physH - 36 * pxY, txtM,
        string.format("Load: %.0f%% (Tgt %d%%)", tonumber(cData.engineLoad) or 0, tonumber(cData.targetLoadPct) or 90))
    setTextAlignment(RenderText.ALIGN_RIGHT)
    renderText(leftX + halfW - 8 * pxX, curTop + physH - 36 * pxY, txtS,
        string.format("%.0f HP (%s)", tonumber(cData.effHp) or 0, tostring(cData.diffMode)))
    self:drawProgressBar(leftX + 8 * pxX, curTop + physH - 52 * pxY, halfW - 16 * pxX, 11 * pxY, loadRatio, loadCol, pxX, pxY)

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(leftX + 8 * pxX, curTop + physH - 70 * pxY, txtS,
        string.format("Speed: %.1f km/h (Lim: %.1f / Van: %.1f)", tonumber(cData.speedKmh) or 0, tonumber(cData.speedLimit) or 0, tonumber(cData.genLimit) or 0))
    renderText(leftX + 8 * pxX, curTop + physH - 87 * pxY, txtS,
        string.format("Fuel: %.1f L/h   |   Total Demand: %.1f HP", tonumber(cData.fuelUsageLh) or 0, tonumber(cData.pTotal) or 0))

    -- Segmented Power Balance Bar
    local segY = curTop + physH - 104 * pxY
    local segW = halfW - 16 * pxX
    local segH = 10 * pxY
    self:drawBorderedBox(leftX + 8 * pxX, segY, segW, segH, COL.bgBar, COL.borderCard, pxX, pxY)
    local pSum = math.max(1.0, (cData.pBase or 0) + (cData.pHeader or 0) + (cData.pProcess or 0) + (cData.pChopper or 0) + (cData.pSoil or 0))
    if (cData.pTotal or 0) > 0.1 then
        local sx = leftX + 8 * pxX + pxX
        local swTotal = segW - pxX * 2
        local segs = {
            { v = cData.pBase or 0, col = COL.pBase },
            { v = cData.pHeader or 0, col = COL.pHeader },
            { v = cData.pProcess or 0, col = COL.pProcess },
            { v = cData.pChopper or 0, col = COL.pChopper },
            { v = cData.pSoil or 0, col = COL.pSoil }
        }
        for _, sg in ipairs(segs) do
            local sw = swTotal * (sg.v / pSum)
            if sw > pxX then
                self:drawRect(sx, segY + pxY, sw, segH - pxY * 2, sg.col)
                sx = sx + sw
            end
        end
    end

    setTextBold(false)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(leftX + 8 * pxX, curTop + 26 * pxY, txtS * 0.92,
        string.format("Base %.0f | Hdr %.0f | Thresh %.0f | Chop %.0f | Soil %.0f HP",
            tonumber(cData.pBase) or 0, tonumber(cData.pHeader) or 0, tonumber(cData.pProcess) or 0,
            tonumber(cData.pChopper) or 0, tonumber(cData.pSoil) or 0))
    if cData.machineType == "forage" then
        setTextColor(COL.textCyan[1], COL.textCyan[2], COL.textCyan[3], 1)
        renderText(leftX + 8 * pxX, curTop + 9 * pxY, txtS * 0.92,
            string.format("Forage: Feed %.1f | Drum %.1f | Blower %.1f HP",
                tonumber(cData.pForageFeed) or 0, tonumber(cData.pForageDrum) or 0, tonumber(cData.pForageBlower) or 0))
    else
        renderText(leftX + 8 * pxX, curTop + 9 * pxY, txtS * 0.90,
            string.format("Gov: vEq %.1f | Avg %.1f / Stdy %.1f kg/s | k %.1f | Entry:%s",
                tonumber(cData.vEq) or 0, tonumber(cData.avgMassKgS) or 0, tonumber(cData.steadyMassKgS) or 0,
                tonumber(cData.kCrop) or 0, fmtBool(cData.isEntryPhase)))
    end

    -- Right Subcard: Field, Header & Two-Component Energy Model
    self:drawBorderedBox(rightX, curTop, halfW, physH, COL.bgCard, COL.borderCard, pxX, pxY)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(rightX + 8 * pxX, curTop + physH - 16 * pxY, txtS, "FIELD, HEADER & CROP ENERGY")

    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(rightX + 8 * pxX, curTop + physH - 36 * pxY, txtM,
        string.format("Field #%d (%s)  |  Crop: %s",
            tonumber(cData.fieldId) or 0, cData.isContract and "CONTRACT" or "OWNED", tostring(cData.currentCrop)))
    setTextBold(false)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(rightX + 8 * pxX, curTop + physH - 54 * pxY, txtS,
        string.format("Fruit: %s  |  Fill: %s", tostring(cData.fruitName), tostring(cData.fillName)))

    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(rightX + 8 * pxX, curTop + physH - 74 * pxY, txtS,
        string.format("Header: %s (%.1fm [%s, %s])",
            tostring(cData.cutterNames ~= "" and cData.cutterNames or "--"),
            tonumber(cData.cutterWidth) or 0, cData.cutterLowered and "DOWN" or "UP", cData.cutterTurnedOn and "ON" or "OFF"))

    setTextBold(true)
    setTextColor(COL.textCyan[1], COL.textCyan[2], COL.textCyan[3], 1)
    renderText(rightX + 8 * pxX, curTop + physH - 96 * pxY, txtM,
        string.format("E_spec: %.2f HP/(t/h)   |   Yield: %.1f t/ha (yRef %.1f)",
            tonumber(cData.eSpec) or 0, tonumber(cData.actualYield) or 0, tonumber(cData.yRef) or 0))
    setTextColor(COL.green[1], COL.green[2], COL.green[3], 1)
    renderText(rightX + 8 * pxX, curTop + physH - 116 * pxY, txtM,
        string.format("Throughput: %.1f t/h  |  %.0f L/h  |  %.2f ha/h",
            tonumber(cData.tph) or 0, tonumber(cData.lph) or 0, tonumber(cData.haph) or 0))

    -- CARD 2B: GOVERNOR, LOOK-AHEAD & ENTRY TRACE DETECTOR
    curTop = curTop - 6 * pxY
    local govH = 112 * pxY
    curTop = curTop - govH
    self:drawBorderedBox(innerX, curTop, innerW, govH, COL.bgCard, COL.borderCard, pxX, pxY)

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(innerX + 8 * pxX, curTop + govH - 16 * pxY, txtS, "GOVERNOR, LOOK-AHEAD & ENTRY DETECTOR")

    local govAct = tostring(cData.govAction or "IDLE")
    local actCol = COL.textCyan
    if govAct:find("SURGE") or govAct:find("BOG_BRK") then
        actCol = COL.red
    elseif govAct:find("BRK") or govAct:find("DAMP") then
        actCol = COL.yellow
    elseif govAct:find("LOOK_CROP") or govAct:find("ACC") then
        actCol = COL.green
    end
    setTextAlignment(RenderText.ALIGN_RIGHT)
    setTextColor(actCol[1], actCol[2], actCol[3], 1)
    renderText(innerX + innerW - 8 * pxX, curTop + govH - 16 * pxY, txtS,
        string.format("Mode: %s | Act: %s", tostring(cData.govModeName or "Predictive"), govAct))

    local motStr = (cData.motorLim == nil and "--")
        or (cData.motorLim == math.huge and "INF")
        or string.format("%.1f", tonumber(cData.motorLim) or 0)
    local smthStr = (cData.smoothedLim == nil and "--")
        or string.format("%.1f", tonumber(cData.smoothedLim) or 0)
    local lookText = (tostring(cData.lookStatus) == "CROP" or tostring(cData.lookStatus) == "CROP_VEH")
        and string.format("%s(%s->%.1f)", tostring(cData.lookStatus), tostring(cData.lookCrop), tonumber(cData.vPred) or 0)
        or tostring(cData.lookStatus or "OFF")

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(false)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(innerX + 8 * pxX, curTop + govH - 33 * pxY, txtS * 0.94,
        string.format("Look: %s | RHM: %.1f | Smth: %s | MotLim: %s | vEq: %.1f",
            lookText, tonumber(cData.calcLimit) or 0, smthStr, motStr, tonumber(cData.vEq) or 0))

    local peakLoad = tonumber(cData.entryPeakLoad) or 0
    local peakCol = (peakLoad >= 98 and COL.red) or ((peakLoad >= 90 and COL.yellow) or COL.green)
    setTextBold(true)
    setTextColor(peakCol[1], peakCol[2], peakCol[3], 1)
    renderText(innerX + 8 * pxX, curTop + govH - 49 * pxY, txtS * 0.94,
        string.format("Last Entry: %.1f km/h -> Peak %.0f%% @ %.1fs (Target %d%%, UnderT %.1fs)",
            tonumber(cData.entrySpd) or 0, peakLoad, tonumber(cData.entryPeakT) or 0,
            tonumber(cData.targetLoadPct) or 90, (tonumber(cData.underloadTimer) or 0) * 0.001))

    setTextBold(false)
    local traceLines = cData.govTraceLines or {}
    if #traceLines == 0 then
        setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
        renderText(innerX + 8 * pxX, curTop + govH - 66 * pxY, txtS * 0.88,
            "Trace: Waiting for crop look-ahead / entry / load transition...")
    else
        local startIdx = math.max(1, #traceLines - 3)
        local rowIdx = 0
        for i = #traceLines, startIdx, -1 do
            local line = traceLines[i]
            local col = COL.textMuted
            if line:find("PEAK") then
                col = COL.red
            elseif line:find("BRAKE") then
                col = COL.yellow
            elseif line:find("LOOK") or line:find("ENTRY") then
                col = COL.textCyan
            elseif line:find("SETTLE") then
                col = COL.green
            end
            setTextColor(col[1], col[2], col[3], 1)
            renderText(innerX + 8 * pxX, curTop + govH - (66 + rowIdx * 13) * pxY, txtS * 0.86, line)
            rowIdx = rowIdx + 1
        end
    end

    -- CARD 3: CONDITIONS, CALIBRATION & SUBSYSTEMS
    curTop = curTop - 6 * pxY
    local calH = 136 * pxY
    curTop = curTop - calH
    self:drawBorderedBox(innerX, curTop, innerW, calH, COL.bgCard, COL.borderCard, pxX, pxY)

    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(innerX + 8 * pxX, curTop + calH - 16 * pxY, txtS, "CONDITIONS, WEEDS, CALIBRATION (Shift+K) & SUBSYSTEMS")

    setTextBold(false)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(innerX + 8 * pxX, curTop + calH - 34 * pxY, txtS * 0.92,
        string.format("Moist: %.1f%% [%s] %.1f-%.1f%% (%.2fx, %+.1f/h, %s) | T:%.0fC D:%.2f F:%.2f | Dew:%.0f%% Soil:%.1f%%(+%.0f%%) | Slp:%.1f(%s)",
            tonumber(cData.moisture) or 0, tostring(cData.mMode or "grain"), tonumber(cData.mMinDry) or 0, tonumber(cData.mLimit) or 14,
            cData.mMult, tonumber(cData.moistTrend) or 0, tostring(cData.microTag or "flat"),
            tonumber(cData.ambientTempC) or 18, tonumber(cData.drynessIndex) or 0, tonumber(cData.soilFrost) or 0,
            tonumber(cData.strawWetPct) or 0, tonumber(cData.soilMoistPct) or 18, tonumber(cData.wetSoilBoostPct) or 0,
            tonumber(cData.slopeAngle) or 0, cData.slopeLeveling and "AL" or tostring(cData.slopeSrc or "root")))
    setTextColor((cData.weedPct > 2 and COL.yellow or COL.textWhite)[1], (cData.weedPct > 2 and COL.yellow or COL.textWhite)[2], (cData.weedPct > 2 and COL.yellow or COL.textWhite)[3], 1)
    renderText(innerX + 8 * pxX, curTop + calH - 51 * pxY, txtS * 0.95,
        string.format("Weeds: %.1f%% (Raw %.1f%%, En:%s) -> HdrDrag:+%.1f%% DrumDrag:+%.1f%% | Wear: Cut %.0f%% / Comb %.0f%%",
            tonumber(cData.weedPct) or 0, tonumber(cData.rawWeedPct) or 0, fmtBool(cData.enableWeedLoad),
            tonumber(cData.weedHdrBoostPct) or 0, tonumber(cData.weedDrumBoostPct) or 0,
            tonumber(cData.cutterDmg) or 0, tonumber(cData.combineDmg) or 0))

    -- Active sliders readout
    local curSet = cData.mem and cData.mem.currentSettings
    local pLine1 = {}
    if curSet and RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getParamsForMachineType then
        local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(cData.machineType)
        for _, pName in ipairs(activeParams) do
            table.insert(pLine1, formatParamReadout(cData.machineType, pName, curSet[pName]))
        end
    end
    setTextColor(COL.textCyan[1], COL.textCyan[2], COL.textCyan[3], 1)
    renderText(innerX + 8 * pxX, curTop + calH - 70 * pxY, txtS * 0.95,
        string.format("Sliders: %s", (#pLine1 > 0 and table.concat(pLine1, " | ") or "Default")))
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    renderText(innerX + 8 * pxX, curTop + calH - 87 * pxY, txtS * 0.95,
        string.format("Straw:%s | Eff:%.0f%% | SetLoss:%.2f%% | ClogRisk:%.2f | RotorExtra:+%.1f%%",
            cData.isSwath and "SWATH" or "CHOPPER", cData.effPct, cData.setLossVal, cData.clogRisk, tonumber(cData.rotorExtraPct) or 0))

    -- Subsystem Diagnostic Pills
    local diagBadgeW = (innerW - 22 * pxX) * 0.5
    local diagBadgeY = curTop + 8 * pxY
    local diagBadgeH = 22 * pxY
    self:drawBadge(innerX + 8 * pxX, diagBadgeY, diagBadgeW, diagBadgeH,
        "SEP: " .. tostring(cData.sepStatus), cData.sepSeverity == 0, cData.sepSeverity == 1)
    self:drawBadge(innerX + 14 * pxX + diagBadgeW, diagBadgeY, diagBadgeW, diagBadgeH,
        "CLN: " .. tostring(cData.clnStatus), cData.clnSeverity == 0, cData.clnSeverity == 1)

    -- CARD 4: LOSSES & CLOGGING (left) + TRIP ODOMETER (right)
    curTop = curTop - 6 * pxY
    local botH = math.max(92 * pxY, curTop - (y + footerH + 6 * pxY))
    curTop = curTop - botH

    -- Left: Losses & Clogging
    self:drawBorderedBox(leftX, curTop, halfW, botH, COL.bgCard, COL.borderCard, pxX, pxY)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(leftX + 8 * pxX, curTop + botH - 16 * pxY, txtS, "LOSSES & CLOGGING")

    local lb = cData.lossBreakdown
    local lossCol = (cData.totalLossPct > 4.0 and COL.red) or (cData.totalLossPct > 1.5 and COL.yellow or COL.green)
    setTextColor(lossCol[1], lossCol[2], lossCol[3], 1)
    renderText(leftX + 8 * pxX, curTop + botH - 34 * pxY, txtM,
        string.format("Loss: %.2f%% (%.1f L) | ClogLoss: +%.2f%%", tonumber(cData.totalLossPct) or 0, tonumber(cData.lossBioL) or 0, tonumber(cData.clogLossPct) or 0))
    setTextBold(false)
    setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
    if lb then
        renderText(leftX + 8 * pxX, curTop + botH - 50 * pxY, txtS * 0.90,
            string.format("Spd %.2f | Set %.2f | Mst %.2f | Wear %.2f | Slp %.2f%%",
                lb.speedPct or 0, lb.settingsPct or 0, lb.moisturePct or 0, lb.wearPct or 0, lb.slopePct or 0))
    else
        renderText(leftX + 8 * pxX, curTop + botH - 50 * pxY, txtS * 0.90, "Loss breakdown is server-side.")
    end

    local clogCol = (cData.clogState >= 3 and COL.red) or (cData.clogState >= 1 and COL.yellow or COL.green)
    setTextBold(true)
    setTextColor(clogCol[1], clogCol[2], clogCol[3], 1)
    renderText(leftX + 8 * pxX, curTop + 53 * pxY, txtS * 0.94,
        string.format("Clog: %.1f%% [%s | %s | Drag +%.1f%% | Spd %.2fx]",
            tonumber(cData.clogLevel) or 0, CLOG_STATE_NAMES[cData.clogState] or "?",
            CLOG_CAUSE_NAMES[cData.clogCause] or "NONE", tonumber(cData.clogDragPct) or 0, tonumber(cData.clogSpeedMult) or 1))
    setTextBold(false)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(leftX + 8 * pxX, curTop + 37 * pxY, txtS * 0.88,
        string.format("Cfg: %s | %s | AI:Immune | Slow:%s",
            cData.clogModeName, cData.clogSensName, fmtBool(cData.clogAutoSlow)))
    renderText(leftX + 8 * pxX, curTop + 22 * pxY, txtS * 0.88,
        string.format("Tmr: CD %.1fs | Rev:%s(%.0f%%) | ManClr:%.0f%%",
            tonumber(cData.clogReingestCD) or 0,
            fmtBool(cData.isClogRev), tonumber(cData.clogRevProg) or 0,
            tonumber(cData.clogManProg) or 0))
    self:drawProgressBar(leftX + 8 * pxX, curTop + 7 * pxY, halfW - 16 * pxX, 10 * pxY, (cData.clogLevel or 0) / 100.0, clogCol, pxX, pxY)

    -- Right: Trip Odometer & Active Physics Config
    self:drawBorderedBox(rightX, curTop, halfW, botH, COL.bgCard, COL.borderCard, pxX, pxY)
    setTextAlignment(RenderText.ALIGN_LEFT)
    setTextBold(true)
    setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
    renderText(rightX + 8 * pxX, curTop + botH - 16 * pxY, txtS, "MACHINE TRIP ODOMETER & PHYSICS FLAGS")

    if cData.trip then
        local t = cData.trip
        local tMass = (t.harvestedMassKg and t.harvestedMassKg > 0) and (t.harvestedMassKg * 0.001) or 0
        local yieldTha = (t.harvestedAreaHa and t.harvestedAreaHa > 0.001) and (tMass / t.harvestedAreaHa) or 0
        setTextColor(COL.textWhite[1], COL.textWhite[2], COL.textWhite[3], 1)
        renderText(rightX + 8 * pxX, curTop + botH - 34 * pxY, txtM,
            string.format("Field #%d | Harv: %.0f L (%.2f t) | Rank: %s",
                tonumber(t.fieldId) or 0, tonumber(t.harvestedLiters) or 0, tonumber(tMass) or 0, tostring(t.efficiencyRank or "A")))
        setTextBold(false)
        renderText(rightX + 8 * pxX, curTop + botH - 51 * pxY, txtS * 0.94,
            string.format("Area: %.2f ha | AvgYield: %.1f t/ha | Dur: %.0f s", tonumber(t.harvestedAreaHa) or 0, tonumber(yieldTha) or 0, tonumber(t.sessionDuration) or 0))
        renderText(rightX + 8 * pxX, curTop + 36 * pxY, txtS * 0.92,
            string.format("Fuel: %.1f L | Active: %s | Boost: +%d%% | LossDiff: %s(%.2fx)",
                tonumber(t.fuelUsedL) or 0, fmtBool(t.isActive), tonumber(cData.powerBoostPct) or 0, cData.lossDiffMode, tonumber(cData.lossMult) or 1))
        setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
        renderText(rightX + 8 * pxX, curTop + 14 * pxY, txtS * 0.88,
            string.format("Flags: Spd:%s Wear:%s Slp:%s Weed:%s Mst:%s Indep:%s AI:%s",
                fmtBool(cData.enableSpeedLimit), fmtBool(cData.enableWearLoss), fmtBool(cData.enableSlopeLoss),
                fmtBool(cData.enableWeedLoad), fmtBool(cData.enableMoisture), fmtBool(cData.enableIndepLaunch), cData.aiTuningName))
    else
        setTextColor(COL.textMuted[1], COL.textMuted[2], COL.textMuted[3], 1)
        renderText(rightX + 8 * pxX, curTop + botH - 40 * pxY, txtS, "No active trip data yet.")
        renderText(rightX + 8 * pxX, curTop + 14 * pxY, txtS * 0.88,
            string.format("Flags: Spd:%s Wear:%s Slp:%s Weed:%s Mst:%s Indep:%s AI:%s",
                fmtBool(cData.enableSpeedLimit), fmtBool(cData.enableWearLoss), fmtBool(cData.enableSlopeLoss),
                fmtBool(cData.enableWeedLoad), fmtBool(cData.enableMoisture), fmtBool(cData.enableIndepLaunch), cData.aiTuningName))
    end

    resetDiagTextState()
end

function RHM_DiagnosticTool:mouseEvent(posX, posY, isDown, isUp, button)
    if not self.isWindowOpen then
        self.isDragging = false
        return false
    end
    if g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible() then
        return false
    end

    local isMMB = (button == 3) or (Input and button == Input.MOUSE_BUTTON_MIDDLE)
    if isDown and isMMB then
        if g_realisticHarvestManager and g_realisticHarvestManager.toggleMouseCursor then
            g_realisticHarvestManager:toggleMouseCursor()
            return true
        end
    end

    local isLMB = (button == 1) or (Input and button == Input.MOUSE_BUTTON_LEFT)
    if not isLMB and not self.isDragging then
        return false
    end

    if isDown and isLMB then
        -- Check interactive buttons first
        for _, btn in ipairs(self.buttons) do
            if self:isPointIn(posX, posY, btn.x, btn.y, btn.w, btn.h) then
                if btn.onClick then
                    btn.onClick()
                end
                return true
            end
        end

        -- Check header drag area
        if self.headerRect and self:isPointIn(posX, posY, self.headerRect.x, self.headerRect.y, self.headerRect.w, self.headerRect.h) then
            self.isDragging = true
            self.dragStartX = posX
            self.dragStartY = posY
            self.dragInitX = self.winX
            self.dragInitY = self.winY
            return true
        end

        -- Consume clicks inside window so vehicle implements aren't triggered
        if self:isPointIn(posX, posY, self.winX, self.winY, self.winW, self.winH) then
            return true
        end
    end

    if self.isDragging and not isUp then
        local dx = posX - self.dragStartX
        local dy = posY - self.dragStartY
        self.winX = clamp(self.dragInitX + dx, 0.005, 1.0 - self.winW - 0.005)
        self.winY = clamp(self.dragInitY + dy, 0.005, 1.0 - self.winH - 0.005)
        return true
    end

    if self.isDragging and isUp then
        self.isDragging = false
        return true
    end

    return false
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
            efficiencyRank = "A", isActive = false, isContract = false,
            reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
        }
        farm.combineTrips = {}
        farm.fieldStats = {}
        farm.seasonHistory = {}
        farm.yearlyStats = {}
        farm.fleetStats = {}
        tracker.isDirty = true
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
