-- ============================================================================
-- RH_CloggingSystem.lua
-- Realistic Harvesting Mod - Harvester Clogging & Feeder Jam Simulation (FS25)
-- ============================================================================
-- Implements progressive feeder/drum clogging driven by real physical load,
-- crop surge, excessive moisture, heavy weeds, and calibration errors.
-- Zero table allocations inside update() to guarantee 0 GC overhead on ticks.
-- ============================================================================

RH_CloggingSystem = {}
local RH_CloggingSystem_mt = Class(RH_CloggingSystem)

-- Clogging severity states
RH_CloggingSystem.STATE_NORMAL      = 0
RH_CloggingSystem.STATE_WARNING     = 1
RH_CloggingSystem.STATE_SLIP_CLUTCH = 2
RH_CloggingSystem.STATE_BLOCKED     = 3

-- Server mode presets
RH_CloggingSystem.MODE_OFF       = 1
RH_CloggingSystem.MODE_REVERSE   = 2
RH_CloggingSystem.MODE_REALISTIC = 3

-- Trigger factors presets
RH_CloggingSystem.FACTOR_OVERLOAD_ONLY = 1
RH_CloggingSystem.FACTOR_ALL           = 2

-- Primary cause codes for UI / Tablet telemetry
RH_CloggingSystem.CAUSE_NONE     = 0
RH_CloggingSystem.CAUSE_OVERLOAD = 1
RH_CloggingSystem.CAUSE_MOISTURE = 2
RH_CloggingSystem.CAUSE_WEEDS    = 3
RH_CloggingSystem.CAUSE_SETTINGS = 4
RH_CloggingSystem.CAUSE_SURGE    = 5

local EXCLUDED_MACHINE_TYPES = {
    cotton = true,
    sugarcane = true,
    grape = true,
    olive = true
}

local SENSITIVITY_MULTIPLIERS = {
    [1] = 0.60, -- Low
    [2] = 1.00, -- Standard
    [3] = 1.50  -- High
}

local SENSITIVITY_EQ_SCALES = {
    [1] = 0.75, -- Low
    [2] = 1.00, -- Standard
    [3] = 1.25  -- High
}

local CAUSE_KEYS = {
    [0] = nil,
    [1] = "rh_clog_cause_overload",
    [2] = "rh_clog_cause_moisture",
    [3] = "rh_clog_cause_weeds",
    [4] = "rh_clog_cause_settings",
    [5] = "rh_clog_cause_surge"
}

local CAUSE_FALLBACKS = {
    [0] = "",
    [1] = "Overload",
    [2] = "High Moisture",
    [3] = "Heavy Weeds",
    [4] = "Poor Calibration",
    [5] = "Mass Surge"
}

function RH_CloggingSystem.new()
    local self = setmetatable({}, RH_CloggingSystem_mt)
    self:reset()
    return self
end

function RH_CloggingSystem:reset()
    self.clogLevel = 0.0                -- 0.0 to 100.0
    self.clogState = RH_CloggingSystem.STATE_NORMAL
    self.clogCause = RH_CloggingSystem.CAUSE_NONE

    self.isPlayerReversing = false
    self.isActivelyReversing = false
    self.manualClearProgress = 0.0      -- 0.0 to 1.0

    self.reingestCooldownTimer = 0.0    -- Brief protection after clearing
    self.smoothedMassKgS = 0.0
    self.justHitSlipClutch = false
    self.justHitBlocked = false
end

function RH_CloggingSystem:getState()
    return self.clogState or RH_CloggingSystem.STATE_NORMAL
end

function RH_CloggingSystem:getLevel()
    return self.clogLevel or 0.0
end

function RH_CloggingSystem.getCauseText(causeCode)
    local code = causeCode or 0
    local key = CAUSE_KEYS[code]
    if key ~= nil and g_i18n ~= nil and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return CAUSE_FALLBACKS[code] or ""
end

function RH_CloggingSystem.isMachineSupported(machineType, vehicle)
    if vehicle ~= nil and vehicle.spec_rh_Combine ~= nil then
        local rhSpec = vehicle.spec_rh_Combine
        if rhSpec.isSugarcaneHarvester == true
            or (rhSpec.combineMemory and rhSpec.combineMemory.currentCrop == "SUGARCANE") then
            return false
        end
    end
    if machineType == nil then
        return true
    end
    return EXCLUDED_MACHINE_TYPES[machineType] ~= true
end

function RH_CloggingSystem:setPlayerReversing(vehicle, isReversing)
    self.isPlayerReversing = isReversing == true
end

function RH_CloggingSystem:clearBlockage(vehicle)
    self.clogLevel = 0.0
    self.clogState = RH_CloggingSystem.STATE_NORMAL
    self.clogCause = RH_CloggingSystem.CAUSE_NONE
    self.isPlayerReversing = false
    self.isActivelyReversing = false
    self.manualClearProgress = 0.0
    self.reingestCooldownTimer = math.max(self.reingestCooldownTimer or 0.0, 1.5)
end

---EN: Returns true only when the thresher/feeder has hard-jammed at 100% (STATE_BLOCKED), halting crop intake simultaneously with full vehicle stop.
function RH_CloggingSystem:isIntakeHalted()
    return (self.clogState == RH_CloggingSystem.STATE_BLOCKED) or ((self.clogLevel or 0.0) >= 100.0)
end

---EN: Returns progressive speed multiplier for player harvesters (AI workers are immune to clogging).
function RH_CloggingSystem:getSpeedMultiplier(isAiWorker, clogAutoSlowdown)
    if isAiWorker then
        return 1.0
    end
    if self.clogState == RH_CloggingSystem.STATE_BLOCKED or (self.clogLevel or 0.0) >= 100.0 then
        return 0.0
    end
    local lvl = self.clogLevel or 0.0
    if clogAutoSlowdown == true and lvl >= 65.0 then
        local t = math.min(1.0, (lvl - 65.0) / 35.0)
        return 0.85 - (t * 0.35)
    end
    return 1.0
end

---EN: Server-side authoritative clogging physics update. Allocates zero tables.
function RH_CloggingSystem:update(
    vehicle, dt, engineLoadPct, massKgS,
    moisturePct, moistureLimitPct, weedRatio, settingsEff,
    machineType, threshingType, isThreshing, isCutterOn, isMovingForward, speedKmh,
    isAiWorker, cloggingMode, clogSensitivity, clogFactors,
    isCutterTurnedOn, strawWetnessRatio, moistureMode
)
    self.justHitSlipClutch = false
    self.justHitBlocked = false
    self.isActivelyReversing = false

    local dtSec = math.min(0.25, math.max(0.0, (dt or 0) * 0.001))
    if dtSec <= 0.0 then
        return
    end

    if self.reingestCooldownTimer > 0.0 then
        self.reingestCooldownTimer = math.max(0.0, self.reingestCooldownTimer - dtSec)
    end

    -- Check feature enablement, supported machine type, external clogging compatibility, and AI immunity
    local extConflict = RH_ModCompatibility and RH_ModCompatibility.hasExternalCloggingMod == true
    local isDisabled = (cloggingMode == RH_CloggingSystem.MODE_OFF)
        or (not RH_CloggingSystem.isMachineSupported(machineType, vehicle))
        or extConflict
        or (isAiWorker == true)

    if isDisabled then
        if self.clogLevel > 0.0 or self.clogState ~= RH_CloggingSystem.STATE_NORMAL then
            self:clearBlockage(vehicle)
        end
        return
    end

    local canRevMotion = ((speedKmh or 0) < 1.2)
        or (vehicle ~= nil and RH_Combine ~= nil and RH_Combine.canReverseFeederMotion ~= nil
            and RH_Combine.canReverseFeederMotion(vehicle) == true)
    if self.isPlayerReversing then
        if self.clogLevel <= 0.0 or ((not canRevMotion) and (speedKmh or 0) >= 2.5) then
            self.isPlayerReversing = false
            self.isActivelyReversing = false
        end
    end

    -- Player holding RH_REVERSE_FEEDER while stopped or reversing: direct server reverse progress for SP/host & MP
    if self.isPlayerReversing and canRevMotion and self.clogLevel > 0.0 then
        local canClearHard = (cloggingMode == RH_CloggingSystem.MODE_REVERSE)
        if self.clogState == RH_CloggingSystem.STATE_BLOCKED and not canClearHard then
            -- Realistic mode: hard blockage stays locked at 100% until cleared manually on foot (RShift+C)
            self.isPlayerReversing = false
            return
        else
            self.isActivelyReversing = true
            local drainRate = (self.clogState == RH_CloggingSystem.STATE_BLOCKED) and 10.5 or 9.5
            self.clogLevel = math.max(0.0, self.clogLevel - drainRate * dtSec)
            if self.clogLevel <= 4.0 then
                self:clearBlockage(vehicle)
            elseif self.clogState == RH_CloggingSystem.STATE_BLOCKED then
                -- In Reverse-Only mode, step down severity cleanly as clog drains just like slip-clutch
                if self.clogLevel < 35.0 then
                    self.clogState = RH_CloggingSystem.STATE_NORMAL
                    if self.clogLevel < 25.0 then
                        self.clogCause = RH_CloggingSystem.CAUSE_NONE
                    end
                elseif self.clogLevel < 50.0 then
                    self.clogState = RH_CloggingSystem.STATE_WARNING
                elseif self.clogLevel < 65.0 then
                    self.clogState = RH_CloggingSystem.STATE_SLIP_CLUTCH
                end
            elseif self.clogState == RH_CloggingSystem.STATE_SLIP_CLUTCH and self.clogLevel < 50.0 then
                self.clogState = (self.clogLevel >= 35.0) and RH_CloggingSystem.STATE_WARNING or RH_CloggingSystem.STATE_NORMAL
                if self.clogLevel < 25.0 then
                    self.clogCause = RH_CloggingSystem.CAUSE_NONE
                end
            end
        end
        return
    end

    -- HARD_BLOCKAGE stays locked until cleared
    if self.clogState == RH_CloggingSystem.STATE_BLOCKED then
        return
    end

    local headerTurnedOn
    if isCutterTurnedOn ~= nil then
        headerTurnedOn = (isCutterTurnedOn == true)
    else
        headerTurnedOn = (isCutterOn == true)
    end

    -- Smooth mass flow for surge detection
    local safeMass = math.max(0.0, massKgS or 0.0)
    local alphaMass = 1.0 - math.exp(-dtSec / 1.8)
    local prevMass = self.smoothedMassKgS
    self.smoothedMassKgS = prevMass + (safeMass - prevMass) * alphaMass

    local sensMult = SENSITIVITY_MULTIPLIERS[clogSensitivity or 2] or 1.0
    local sensEqScale = SENSITIVITY_EQ_SCALES[clogSensitivity or 2] or 1.0
    local load = math.max(0.0, engineLoadPct or 0.0)

    -- Machine type & threshing geometry factors
    local typeMult = 1.0
    if machineType == "forage" then
        typeMult = 0.96
    elseif machineType == "root" then
        typeMult = 0.85
    elseif machineType == "grain" then
        if threshingType == "rotor" then
            typeMult = 0.92
        elseif threshingType == "walker" then
            typeMult = 1.08
        end
    end

    -- Nonlinear load multiplier for chronic equilibrium: gentle at 55-80% load so slowing down relieves clogging,
    -- steep above 80% so greedy speed in wet/weedy conditions pushes feeder/drum into slip-clutch (65%+) -> 100%.
    local loadEqFactor = 0.25
    if load > 80.0 then
        local t = (load - 80.0) / 15.0
        loadEqFactor = math.min(2.30, 0.75 + (t * 1.05) + ((t * t) * 0.30))
    elseif load > 55.0 then
        loadEqFactor = 0.25 + ((load - 55.0) / 25.0) * 0.50
    end

    local isActivelyFeeding = isThreshing and isCutterOn and isMovingForward and safeMass > 0.15 and self.reingestCooldownTimer <= 0.0

    local eqMoisture = 0.0
    local eqWeeds = 0.0
    local eqSettings = 0.0
    local rateOverload = 0.0
    local rateSurge = 0.0
    local rateSevereCalib = 0.0

    if isThreshing and isMovingForward and self.reingestCooldownTimer <= 0.0 then
        -- 1. Acute Engine Overload (deadband: load < 103% never triggers pure overload jam)
        if load >= 103.0 then
            local excessLoad = (load - 102.0) / 15.0
            rateOverload = (excessLoad ^ 1.30) * 3.2
        end

        -- 2. Environmental & Calibration factors (only when clogFactors == 2 and actively cutting crop)
        if clogFactors ~= RH_CloggingSystem.FACTOR_OVERLOAD_ONLY and isActivelyFeeding then
            -- Resolve machine calibration risk from sliders (0.0 inside Green Zone -> >0 when misaligned)
            local calibRisk = 0.0
            if vehicle and vehicle.spec_rh_Combine then
                local rhSpec = vehicle.spec_rh_Combine
                calibRisk = (rhSpec.loadCalculator and rhSpec.loadCalculator.settingsClogRisk)
                    or (rhSpec.combineMemory and rhSpec.combineMemory.settingsClogRisk)
                    or 0.0
            end
            if calibRisk <= 0.0 and (settingsEff or 1.0) < 0.99 then
                calibRisk = (1.0 - (settingsEff or 1.0)) * 4.5
            end
            if load >= 25.0 and calibRisk > 0.03 then
                eqSettings = calibRisk * 120.0 * loadEqFactor
                if calibRisk > 0.50 and load >= 45.0 then
                    rateSevereCalib = (calibRisk - 0.50) * 0.65 * math.min(1.35, loadEqFactor)
                end
            end

            -- Excess moisture & dew equilibrium: calibrated machines stabilize below Slip Clutch at moderate load,
            -- creating steady drag & warnings without inevitably locking at 100% every minute unless pushed too hard.
            local mPct = moisturePct or 0.0
            local mLim = moistureLimitPct or 14.0
            local sWet = strawWetnessRatio or 0.0
            local mMode = moistureMode or ((machineType == "root") and "soil" or "grain")
            local wetCalibRelief = math.max(0.0, 1.0 - math.min(1.0, calibRisk * 1.8))

            if mMode == "soil" then
                local soilYellowMargin = 2.0 + (3.5 * wetCalibRelief)
                if load >= 45.0 and mPct > (mLim + soilYellowMargin) then
                    local soilExcess = (mPct - (mLim + soilYellowMargin)) / 7.5
                    eqMoisture = soilExcess * 86.0 * loadEqFactor * (1.0 - 0.55 * wetCalibRelief)
                end
            else
                local yellowMargin = 1.5 + (2.5 * wetCalibRelief)
                if load >= 45.0 and mPct > (mLim + yellowMargin) then
                    local yellowSpanTop = math.min(mPct, mLim + 4.0)
                    local yellowExcess = math.max(0.0, yellowSpanTop - (mLim + yellowMargin)) / 4.0
                    eqMoisture = eqMoisture + (yellowExcess * 42.0 * loadEqFactor)
                end

                if load >= 45.0 and mPct > (mLim + 4.0) then
                    local redSpan = (mMode == "windrow" or mMode == "forage") and 7.5 or 5.0
                    local redExcess = (mPct - (mLim + 4.0)) / redSpan
                    eqMoisture = eqMoisture + (redExcess * 108.0 * loadEqFactor * (1.0 - 0.60 * wetCalibRelief))
                end

                if load >= 50.0 and sWet > 0.55 then
                    local dewExcess = (sWet - 0.55) / 0.45
                    eqMoisture = eqMoisture + (dewExcess * 46.0 * loadEqFactor * (1.0 - 0.75 * wetCalibRelief))
                end
            end

            -- Green weeds wrapping onto auger/drum
            local wRatio = weedRatio or 0.0
            local isDampWeeds = (mMode ~= "soil") and ((mPct > (mLim + 1.5)) or (sWet > 0.50))
            local weedLoadThreshold = isDampWeeds and 62.0 or 74.0
            if load >= weedLoadThreshold and wRatio > 0.05 then
                local wExcess = math.min(1.75, (wRatio - 0.05) / 0.45)
                local wLoad = math.max(0.25, math.min(1.85, (load - (weedLoadThreshold - 6.0)) / 18.0))
                eqWeeds = wExcess * (isDampWeeds and 58.0 or 48.0) * wLoad
            end

            -- Sudden mass slug surge (dense patch or heavy windrow at >=85% load)
            if load >= 85.0 and safeMass > 1.8 and prevMass > 0.5 and safeMass > (prevMass * 1.45) then
                rateSurge = math.min(3.5, (safeMass / prevMass - 1.45) * 3.0)
            end
        end
    end

    local eqTarget = (eqMoisture + eqWeeds + eqSettings) * sensEqScale * typeMult
    local acuteRate = (rateOverload + rateSurge + rateSevereCalib) * sensMult * typeMult

    if self.clogLevel >= 70.0 and isActivelyFeeding and (eqTarget >= 65.0 or acuteRate > 0.05 or load >= 86.0) then
        -- Active slip-clutch friction runaway only when underlying cause remains unresolved
        acuteRate = acuteRate + (0.35 * sensMult)
    end

    if isActivelyFeeding then
        local highLevelDamper = (self.clogLevel >= 75.0) and 0.85 or ((self.clogLevel >= 65.0) and 0.90 or 1.0)
        if acuteRate > 0.05 or self.clogLevel < eqTarget then
            local approachRate = 0.0
            if self.clogLevel < eqTarget then
                approachRate = math.min(1.85 * sensMult, ((eqTarget - self.clogLevel) / 32.0) * sensMult)
            end
            local netPos = (approachRate + acuteRate) * highLevelDamper
            if acuteRate <= 0.05 then
                self.clogLevel = math.min(eqTarget, self.clogLevel + netPos * dtSec)
            else
                self.clogLevel = math.min(100.0, self.clogLevel + netPos * dtSec)
            end

            -- Determine dominant physical cause for HUD/Tablet diagnostics
            local maxScore = rateOverload
            local cause = RH_CloggingSystem.CAUSE_OVERLOAD
            local mScore = eqMoisture / 30.0
            local wScore = eqWeeds / 30.0
            local sScore = (eqSettings / 30.0) + rateSevereCalib
            if mScore > maxScore then
                maxScore = mScore
                cause = RH_CloggingSystem.CAUSE_MOISTURE
            end
            if wScore > maxScore then
                maxScore = wScore
                cause = RH_CloggingSystem.CAUSE_WEEDS
            end
            if sScore > maxScore then
                maxScore = sScore
                cause = RH_CloggingSystem.CAUSE_SETTINGS
            end
            if rateSurge > maxScore then
                maxScore = rateSurge
                cause = RH_CloggingSystem.CAUSE_SURGE
            end
            if maxScore > 0.05 then
                self.clogCause = cause
            end
        elseif self.clogLevel > eqTarget then
            -- Active drum self-clearing back down toward eqTarget when load/speed is reduced
            local clearSpeed = (load <= 72.0) and 1.25 or ((load <= 82.0) and 0.75 or 0.35)
            if self.clogLevel >= 65.0 then
                clearSpeed = clearSpeed * 0.65
            end
            self.clogLevel = math.max(eqTarget, self.clogLevel - clearSpeed * dtSec)
            if self.clogLevel <= 1.0 then
                self.clogLevel = 0.0
                self.clogCause = RH_CloggingSystem.CAUSE_NONE
            end
        end
    elseif isThreshing and headerTurnedOn then
        -- Empty purge on headlands / stationary: faster self-clearing while both combine and header run empty
        if acuteRate > 0.05 then
            self.clogLevel = math.min(100.0, self.clogLevel + acuteRate * dtSec)
            self.clogCause = RH_CloggingSystem.CAUSE_OVERLOAD
        elseif self.clogLevel > 0.0 then
            local decayRate = (self.clogLevel < 65.0) and 2.5 or (((speedKmh or 0) < 0.8) and 1.5 or 0.0)
            if decayRate > 0.0 then
                self.clogLevel = math.max(0.0, self.clogLevel - decayRate * dtSec)
                if self.clogLevel <= 1.0 then
                    self.clogLevel = 0.0
                    self.clogCause = RH_CloggingSystem.CAUSE_NONE
                end
            end
        end
    end

    -- State transitions with clean hysteresis (35% Warning, 65% Slip Clutch, 100% Hard Blockage)
    if self.clogLevel >= 100.0 then
        self.clogLevel = 100.0
        self.clogState = RH_CloggingSystem.STATE_BLOCKED
        self.justHitBlocked = true
        if vehicle and vehicle.setIsTurnedOn and vehicle.getIsTurnedOn and vehicle:getIsTurnedOn() then
            vehicle:setIsTurnedOn(false, true)
        end
    elseif self.clogLevel >= 65.0 or (self.clogState == RH_CloggingSystem.STATE_SLIP_CLUTCH and self.clogLevel >= 50.0) then
        if self.clogState < RH_CloggingSystem.STATE_SLIP_CLUTCH then
            self.justHitSlipClutch = true
        end
        self.clogState = RH_CloggingSystem.STATE_SLIP_CLUTCH
    elseif self.clogLevel >= 35.0 or (self.clogState == RH_CloggingSystem.STATE_WARNING and self.clogLevel >= 25.0) then
        self.clogState = RH_CloggingSystem.STATE_WARNING
    else
        self.clogState = RH_CloggingSystem.STATE_NORMAL
        if self.clogLevel < 5.0 then
            self.clogCause = RH_CloggingSystem.CAUSE_NONE
        end
    end
end

---EN: Handles client-side hold progress when player holds RH_CLEAR_CLOG on foot near header/feeder.
---Returns true when clearing finishes this tick.
function RH_CloggingSystem:processManualClearTick(vehicle, dt, isHolding)
    if self.clogState ~= RH_CloggingSystem.STATE_BLOCKED then
        self.manualClearProgress = 0.0
        return false
    end
    if not isHolding then
        self.manualClearProgress = math.max(0.0, (self.manualClearProgress or 0.0) - (dt * 0.001) * 0.25)
        return false
    end

    local durationSec = 10.0
    self.manualClearProgress = math.min(1.0, (self.manualClearProgress or 0.0) + (dt * 0.001) / durationSec)
    if self.manualClearProgress >= 1.0 then
        self.manualClearProgress = 0.0
        return true
    end
    return false
end
