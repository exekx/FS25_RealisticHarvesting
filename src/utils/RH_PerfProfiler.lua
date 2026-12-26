-- EN: Lightweight zero-allocation performance profiler for Realistic Harvesting (console: 'rhmPerf').
--     Initializes the shared RHM_DiagnosticTool / RH_Diagnostics namespace.
-- UA: Легкий профайлер продуктивності без алокацій для Realistic Harvesting (консоль: 'rhmPerf').
--     Ініціалізує спільний простір імен RHM_DiagnosticTool / RH_Diagnostics.

RHM_DiagnosticTool = RHM_DiagnosticTool or {}
RH_Diagnostics = RHM_DiagnosticTool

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

-- Shared diagnostic lookup tables for RH_Diagnostics & RH_DiagnosticOverlay
RHM_DiagnosticTool.CLOG_STATE_NAMES = CLOG_STATE_NAMES
RHM_DiagnosticTool.CLOG_CAUSE_NAMES = CLOG_CAUSE_NAMES
RHM_DiagnosticTool.CLOG_MODE_NAMES = CLOG_MODE_NAMES
RHM_DiagnosticTool.MOTOR_DIFF_NAMES = MOTOR_DIFF_NAMES
RHM_DiagnosticTool.LOSS_DIFF_NAMES = LOSS_DIFF_NAMES
RHM_DiagnosticTool.CLOG_SENS_NAMES = CLOG_SENS_NAMES
RHM_DiagnosticTool.CLOG_FACTORS_NAMES = CLOG_FACTORS_NAMES
RHM_DiagnosticTool.AI_TUNING_NAMES = AI_TUNING_NAMES
RHM_DiagnosticTool.COL = COL
