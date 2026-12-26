-- EN: Coupled 2-stage calibration physics solver, Tier 4 strategy optimizer, advisor hints,
--     and subsystem diagnostics extracted from RHM_CombineMemory.
-- UA: Спряжений 2-стадійний солвер калібрування, оптимізатор стратегій Tier 4, підказки радника та діагностика.

RH_CalibrationSolver = {}

local getEnvironmentContext = RHM_CombineMemory.getEnvironmentContext

local resolveStableYield = RHM_CombineMemory.resolveStableYield

function RHM_CombineMemory:_fillLiveContext(context)
    if context then
        return context
    end
    local rhmSpec = self.combine and self.combine.spec_rhm_Combine
    if not rhmSpec then
        return nil
    end
    self._cachedContext = self._cachedContext or {}
    local ctx = self._cachedContext
    local dayTimeHours, isRaining = getEnvironmentContext()
    ctx.machineType = self.machineType
    ctx.moisture = (rhmSpec.data and rhmSpec.data.moisture) or 0
    ctx.moistureLimit = (rhmSpec.data and rhmSpec.data.moistureLimit) or nil
    ctx.moistureMinDry = (rhmSpec.data and rhmSpec.data.moistureMinDry) or nil
    ctx.dryLossRate = (rhmSpec.data and rhmSpec.data.dryLossRate) or nil
    ctx.soilFrost = (rhmSpec.data and rhmSpec.data.soilFrost) or nil
    ctx.soilTypeIdx = (rhmSpec.data and rhmSpec.data.soilTypeIdx) or nil
    ctx.moistureMode = (rhmSpec.data and rhmSpec.data.moistureMode) or nil
    ctx.strawWetnessRatio = (rhmSpec.data and rhmSpec.data.strawWetnessRatio) or nil
    ctx.soilMoisturePct = (rhmSpec.data and rhmSpec.data.soilMoisturePct) or nil
    ctx.soilWetnessRatio = (rhmSpec.data and rhmSpec.data.soilWetnessRatio) or nil
    ctx.drynessIndex = (rhmSpec.data and rhmSpec.data.drynessIndex) or 0
    ctx.bodyRollDeg = (rhmSpec.data and rhmSpec.data.bodyRollDeg) or 0
    ctx.bodyPitchDeg = (rhmSpec.data and rhmSpec.data.bodyPitchDeg) or 0
    ctx.yield = resolveStableYield(rhmSpec)
    ctx.weedRatio = (rhmSpec.data and rhmSpec.data.weedRatio) or (rhmSpec.loadCalculator and rhmSpec.loadCalculator.currentWeedRatio) or 0
    ctx.isPickup = (rhmSpec.data and rhmSpec.data.isPickup) or false
    ctx.fillType = rhmSpec.lastFillType or (rhmSpec.trip and rhmSpec.trip.fillTypeIndex)
    ctx.fruitType = rhmSpec.lastFruitType
    ctx.dayTime = dayTimeHours
    ctx.isRaining = isRaining
    ctx.skipEnvOffsets = false
    return ctx
end

-- Helper: returns dry physical base template (zero hot-loop allocations).
function RHM_CombineMemory:_getDryBaseTemplate(cropName, context)
    self._dryBaseCtx = self._dryBaseCtx or {}
    local bc = self._dryBaseCtx
    bc.machineType = self.machineType
    bc.skipEnvOffsets = true
    bc.fillType = context and context.fillType or nil
    bc.fruitType = context and context.fruitType or nil
    bc.isPickup = context and context.isPickup or nil
    return RHM_CombineSettingsDatabase:getSettingsForCrop(cropName, bc)
end

-- Helper: reads physical scalars for coupled evaluation (zero allocations).
function RHM_CombineMemory:_readEnvScalars(cropName, baseTemplate, context)
    local rhmSpec = self.combine and self.combine.spec_rhm_Combine
    local d = rhmSpec and rhmSpec.data
    local settingsMgr = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local isMoistOn = (settingsMgr == nil) or (settingsMgr.enableMoisture ~= false)
    local moistPct = isMoistOn and ((context and context.moisture) or (d and d.moisture) or 0.0) or 0.0
    local moistLim = (context and context.moistureLimit) or (d and d.moistureLimit) or (baseTemplate and baseTemplate.moistureLimit) or 14.5
    local moistMinDry = (context and context.moistureMinDry) or (d and d.moistureMinDry) or math.max(5.0, moistLim - 4.0)
    local moistMode = (context and context.moistureMode) or (d and d.moistureMode) or "grain"
    local isRootMode = (self.machineType == "root" or moistMode == "soil")
    local wetEx = (isMoistOn and not isRootMode and moistPct > 0.1) and math.max(0.0, moistPct - moistLim) or 0.0
    local dryEx = (isMoistOn and not isRootMode and moistPct > 0.1 and moistMode == "grain") and math.max(0.0, moistMinDry - moistPct) or 0.0

    local dewEx = 0.0
    if isMoistOn then
        local sw = (context and context.strawWetnessRatio)
        if sw == nil and d then sw = d.strawWetnessRatio end
        if sw ~= nil then
            dewEx = math.max(0.0, sw - 0.22)
        else
            local hr = (context and context.dayTime)
            if hr == nil then hr = select(1, getEnvironmentContext()) end
            local diur = math.cos(((hr or 12.0) - 3.0) * 0.2617993877991494)
            dewEx = (diur > 0) and (diur * 0.65) or 0.0
        end
    end

    local rainF = 0.0
    if isMoistOn then
        local rFlag = context and context.isRaining
        if rFlag == nil then rFlag = select(2, getEnvironmentContext()) end
        if rFlag == true then rainF = 1.0 end
    end

    local weedF = math.max(0.0, math.min(1.0, (context and context.weedRatio) or (d and d.weedRatio) or 0.0))
    local roll = (context and context.bodyRollDeg) or (d and d.bodyRollDeg) or 0.0
    local pitch = (context and context.bodyPitchDeg) or (d and d.bodyPitchDeg) or 0.0
    local slopeDeg = math.min(14.0, math.abs(roll) * 0.85 + math.abs(pitch) * 0.45)
    local slopeNorm = math.max(0.0, slopeDeg - 2.0) / 10.0
    local yieldTHa = (context and context.yield) or (d and d.yield) or 7.5
    local flowNorm = math.max(-0.5, math.min(1.2, (yieldTHa - 7.5) / 6.0))
    local isWearOn = (settingsMgr == nil) or (settingsMgr.enableWearLoss ~= false)
    local dmg = (self.combine and self.combine.getDamageAmount and self.combine:getDamageAmount()) or 0.0
    local wearF = isWearOn and math.max(0.0, (dmg - 0.30) / 0.70) or 0.0
    local soilWetRatio = (isMoistOn and ((context and context.soilWetnessRatio) or (d and d.soilWetnessRatio))) or 0.0
    local soilFrost = (isMoistOn and ((context and context.soilFrost) or (d and d.soilFrost))) or 0.0
    local drynessIdx = (isMoistOn and ((context and context.drynessIndex) or (d and d.drynessIndex))) or 0.0
    return moistPct, moistLim, moistMinDry, moistMode, isMoistOn, wetEx, dryEx, dewEx, rainF, weedF, slopeNorm, flowNorm, wearF, soilWetRatio, soilFrost, drynessIdx
end

-- Core zero-allocation coupled 2-stage evaluator for an arbitrary settings table `s`.
function RHM_CombineMemory:_evaluateCoupled(cropName, s, context, out)
    local baseTemplate = self:_getDryBaseTemplate(cropName, context)
    if not baseTemplate or not s then
        return nil
    end
    local rhmSpecQ = self.combine and self.combine.spec_rhm_Combine
    local settingsMgr = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local isQualityOn = (settingsMgr == nil) or ((settingsMgr.grainQualityMode or 3) > 1)
    local mType = self.machineType
    local isGrain = (mType == "grain")
    local isRoot = (mType == "root")
    local isGrapeOrOlive = (mType == "grape" or mType == "olive")
    local isForage = (mType == "forage")
    local canonUpper = (RHM_CombineSettingsDatabase.getCanonicalCropName and RHM_CombineSettingsDatabase:getCanonicalCropName(cropName)) or string.upper(tostring(cropName or ""))
    local isSugarcane = (canonUpper == "SUGARCANE" or canonUpper == "CANE")

    local moistPct, moistLim, _, moistMode, isMoistOn, wetEx, dryEx, dewEx, rainF, weedF, slopeNorm, flowNorm, wearF, soilWetRatio, soilFrost, drynessIdx
        = self:_readEnvScalars(canonUpper, baseTemplate, context)

    local R_b = (baseTemplate.rotor and baseTemplate.rotor.optimal) or 50
    local C_b = (baseTemplate.feeder and baseTemplate.feeder.optimal) or (baseTemplate.concave and baseTemplate.concave.optimal) or 35
    local F_b = (baseTemplate.fan and baseTemplate.fan.optimal) or 60
    local U_b = (baseTemplate.upperSieve and baseTemplate.upperSieve.optimal) or 47
    local L_b = (baseTemplate.lowerSieve and baseTemplate.lowerSieve.optimal) or 28

    local rotor = s.rotor or R_b
    local feeder = s.feeder or s.concave or C_b
    local fan = s.fan or F_b
    local upper = s.upperSieve or U_b
    local lower = s.lowerSieve or L_b

    local sepLossPct = 0.0
    local clnLossPct = 0.0
    local tailingsPct = 0.0
    local impurityPct = 0.0
    local crackedPct = 0.0
    local effPenalty = 0.0
    local lossPenalty = 0.0
    local sieveSpeedBonus = 0.0
    local clogRisk = 0.0
    local hasQual = false
    local ignoreMoist = false

    local hasExtMoist = (RHM_MoistureAdapter and RHM_MoistureAdapter.hasExternalPricingProvider
        and RHM_MoistureAdapter.hasExternalPricingProvider()) or false

    if isGrain then
        local dens = 0.75
        if RHM_UnitConverter and RHM_UnitConverter.getCropDensityKgPerLiter then
            dens = RHM_UnitConverter.getCropDensityKgPerLiter((context and context.fillType) or canonUpper) or 0.75
        end
        local hasStraw = (rhmSpecQ and rhmSpecQ.loadCalculator and rhmSpecQ.loadCalculator.lastCropHasStraw == true) or false
        local frag, buoy, chaffK, tough = 1.0, 1.0, 1.0, 1.0
        if RHM_CombineSettingsDatabase.getCropPhysicalPassport then
            frag, buoy, chaffK, tough = RHM_CombineSettingsDatabase:getCropPhysicalPassport(canonUpper, dens, hasStraw)
        end

        -- Stage 1: Coupled Threshing & Separation (rotor <-> concave/feeder)
        local I_act = (rotor - R_b) - (feeder - C_b) * 0.85
        local I_req = (wetEx * 1.45 + dewEx * 6.5 + rainF * 4.5 + weedF * 4.0 + wearF * 6.0 - dryEx * 2.4) * tough
        local uThresh = math.max(0.0, I_req - I_act)
        local oThresh = math.max(0.0, I_act - I_req)

        local cPinch = math.max(0.0, (C_b - 6.0) - feeder)
        local cTooWide = math.max(0.0, feeder - (C_b + 12.0 + wetEx * 0.4 + dryEx * 0.8))
        local rTooLow = math.max(0.0, (R_b - 12.0) - rotor)
        local rOverTip = math.max(0.0, rotor - (R_b + 4.0 + wetEx * 0.6))

        sepLossPct = 0.08 + 0.0095 * (uThresh ^ 1.55) + 0.006 * (cTooWide ^ 1.45) + 0.0045 * (rTooLow ^ 1.45) + slopeNorm * 0.25
        local extraChaff = oThresh * 0.35 * chaffK

        -- Stage 2: Coupled Cleaning Shoe (fan <-> upperSieve <-> lowerSieve + Tailings)
        local F_req = math.max(8.0, math.min(94.0, F_b + wetEx * 0.85 + dewEx * 3.5 + rainF * 3.0 + weedF * 7.5 + flowNorm * 3.0 + extraChaff * 0.35 - dryEx * 1.2))
        local U_req = math.max(10.0, math.min(94.0, U_b + flowNorm * 4.5 + wetEx * 0.55 + weedF * 4.0 + slopeNorm * 3.5 + extraChaff * 0.18))
        local L_req = math.max(6.0, math.min(90.0, L_b + flowNorm * 3.0 + wetEx * 0.35))

        local fanDef = math.max(0.0, F_req - fan)
        local fanExc = math.max(0.0, fan - F_req)
        local uTight = math.max(0.0, U_req - upper)
        local uWide = math.max(0.0, upper - U_req)
        local lTight = math.max(0.0, L_req - lower)
        local lWide = math.max(0.0, lower - L_req)

        tailingsPct = math.max(2.0, math.min(100.0,
            9.0 + math.max(0.0, flowNorm) * 6.0
            + uThresh * 0.60
            + uWide * 1.45 * chaffK
            + lTight * 2.00
            + fanDef * 1.00 * chaffK
            + weedF * 14.0
            + wetEx * 1.6
            + slopeNorm * 5.0
            - math.min(4.5, lWide * 0.45)))

        local matAmp = 1.0 + math.min(0.95, fanDef * 0.025 + weedF * 0.35)
        clnLossPct = 0.07
            + 0.011 * (uTight ^ 1.48) * matAmp
            + 0.010 * (fanExc ^ 1.48) * buoy
            + 0.0045 * (fanDef ^ 1.38) * chaffK
            + math.max(0.0, tailingsPct - 58.0) * 0.095
            + slopeNorm * 0.22 * (1.0 + uTight * 0.04)

        lossPenalty = math.max(0.0, math.min(25.0, (sepLossPct + clnLossPct) - 0.15))
        effPenalty = math.max(0.0, math.min(25.0, cPinch * 0.45 + oThresh * 0.22 + uThresh * 0.18 + rOverTip * 0.08 + math.max(0.0, tailingsPct - 18.0) * 0.20))

        if lWide > 0.5 and uTight < 2.0 and tailingsPct < 24.0 and uThresh < 4.5 then
            sieveSpeedBonus = math.min(5.5, lWide * 0.75 + math.min(2.0, uWide * 0.35))
        end

        -- Honest physical clogging: high fan and wide lower sieve NEVER add clog risk.
        local drumRisk = (math.max(0.0, uThresh - 8.0) / 28.0) * 0.90
            + (math.max(0.0, cPinch - 6.0) / 18.0) * 0.85
            + (math.max(0.0, rTooLow - 6.0) / 22.0) * 0.70
        local shoeRisk = (math.max(0.0, tailingsPct - 55.0) / 35.0) * 1.15
            + ((fanDef > 12.0 and uTight > 6.0) and 0.35 or 0.0)
        clogRisk = math.min(1.5, drumRisk + shoeRisk)

        if isQualityOn then
            hasQual = true
            local impRelief = math.min(0.55, fanExc * 0.065 + lTight * 0.075)
            local weedTerm = (weedF > 0.001) and ((weedF ^ 0.90) * 5.8 * (1.0 + math.min(0.35, wetEx * 0.05))) or 0.0
            impurityPct = math.max(0.25, math.min(18.0,
                0.75 + lWide * 0.22 * chaffK + uWide * 0.11 * chaffK + fanDef * 0.19 * chaffK
                + oThresh * 0.04 * (hasStraw and 1.15 or 0.70)
                + weedTerm + wetEx * 0.18 + wearF * 2.2 + slopeNorm * 0.45 - impRelief))

            local dryAmp = 1.0 + math.min(1.25, dryEx * 0.28)
            local crkRelief = math.min(0.45, math.max(0.0, R_b - rotor) * 0.035 + math.max(0.0, feeder - C_b) * 0.04)
            crackedPct = math.max(0.20, math.min(20.0,
                0.55 * frag * (1.0 + dryEx * 0.16)
                + oThresh * 0.17 * frag * dryAmp
                + cPinch * 0.28 * frag * dryAmp
                + rOverTip * 0.07 * frag * dryAmp
                + math.max(0.0, tailingsPct - 22.0) * 0.055 * frag * dryAmp
                + wearF * 2.2 * frag - crkRelief))
            ignoreMoist = hasExtMoist or (not isMoistOn)
        end

    elseif isRoot then
        -- Root / Veg coupled model: feeder (digger speed) x rotor (roller) x fan (cleaner airflow)
        -- Sticky dirt adhesion ramps only once soil passes optimal moisture (~19.8%, soilWetRatio > 0.30)
        local soilSticky = math.max(0.0, (soilWetRatio - 0.30) / 0.70)
        local R_req = math.max(10.0, math.min(92.0, R_b + soilSticky * 8.0 + weedF * 6.0 - soilFrost * 6.0))
        local F_req = math.max(10.0, math.min(92.0, F_b + soilSticky * 10.0 + weedF * 8.0))
        local C_req = math.max(10.0, math.min(92.0, C_b + flowNorm * 4.0 - soilSticky * 6.0))

        local rDef = math.max(0.0, R_req - rotor)
        local rExc = math.max(0.0, rotor - R_req)
        local fDef = math.max(0.0, F_req - fan)
        local fExc = math.max(0.0, fan - F_req)
        local cDef = math.max(0.0, C_req - feeder)
        local cExc = math.max(0.0, feeder - C_req)

        sepLossPct = 0.06 + 0.008 * (cDef ^ 1.45) + 0.006 * (rDef ^ 1.42)
        clnLossPct = 0.06 + 0.008 * (fExc ^ 1.45) + 0.007 * (rExc ^ 1.42) + 0.005 * (fDef ^ 1.38)
        lossPenalty = math.max(0.0, math.min(25.0, (sepLossPct + clnLossPct) - 0.12))
        effPenalty = math.max(0.0, math.min(25.0, cDef * 0.35 + cExc * 0.25 + rExc * 0.20 + fDef * 0.18))
        clogRisk = math.min(1.5, (math.max(0.0, cExc - 12.0) / 28.0) * 0.75 + (math.max(0.0, rDef - 12.0) / 28.0) * 0.70 + (math.max(0.0, fDef - 14.0) / 30.0) * 0.60)

        if isQualityOn and not isSugarcane then
            hasQual = true
            local isSubterranean = (moistMode == "soil")
            local dirtSoil = isSubterranean and (soilSticky * 6.5) or 0.0
            local frostBruise = isSubterranean and (soilFrost * 4.5) or 0.0
            local impRelief = math.min(0.45, fExc * 0.05 + rExc * 0.04)
            local crkRelief = math.min(0.40, rDef * 0.04)
            impurityPct = math.max(0.25, math.min(18.0, 0.70 + dirtSoil + weedF * 5.0 + fDef * 0.22 + rDef * 0.14 + wearF * 2.2 - impRelief))
            crackedPct = math.max(0.20, math.min(20.0, 0.55 + rExc * 0.28 + frostBruise + drynessIdx * 2.5 + wearF * 2.4 - crkRelief))
            ignoreMoist = true
        end

    elseif isGrapeOrOlive then
        -- Grape / Olive coupled model: rotor (shakers) x feeder (conveyor) x fan (extractor)
        local R_req = math.max(15.0, math.min(92.0, R_b + dewEx * 4.0 + rainF * 3.0))
        local C_req = math.max(15.0, math.min(92.0, C_b + flowNorm * 4.0))
        local Fn_req = math.max(15.0, math.min(92.0, F_b + weedF * 5.0 + dewEx * 3.0))

        local rDef = math.max(0.0, R_req - rotor)
        local rExc = math.max(0.0, rotor - R_req)
        local cDef = math.max(0.0, C_req - feeder)
        local cExc = math.max(0.0, feeder - C_req)
        local fnDef = math.max(0.0, Fn_req - fan)
        local fnExc = math.max(0.0, fan - Fn_req)

        sepLossPct = 0.06 + 0.011 * (rDef ^ 1.48) + 0.005 * (cDef ^ 1.40)
        clnLossPct = 0.06 + 0.011 * (fnExc ^ 1.48) + 0.004 * (fnDef ^ 1.35)
        lossPenalty = math.max(0.0, math.min(25.0, (sepLossPct + clnLossPct) - 0.12))
        effPenalty = math.max(0.0, math.min(25.0, rExc * 0.22 + cDef * 0.30 + cExc * 0.22))
        clogRisk = math.min(1.5, (math.max(0.0, cDef - 12.0) / 28.0) * 0.65 + (math.max(0.0, fnDef - 14.0) / 30.0) * 0.55)

        if isQualityOn then
            hasQual = true
            local impRelief = math.min(0.40, fnExc * 0.05)
            local crkRelief = math.min(0.40, rDef * 0.05)
            impurityPct = math.max(0.25, math.min(18.0, 0.70 + fnDef * 0.25 + wearF * 2.0 - impRelief))
            crackedPct = math.max(0.20, math.min(20.0, 0.60 + rExc * 0.29 + wearF * 2.2 - crkRelief))
            ignoreMoist = hasExtMoist or (not isMoistOn)
        end

    elseif isForage then
        local R_req = math.max(15.0, math.min(95.0, R_b + dewEx * 5.0 + wetEx * 0.35 + rainF * 4.0))
        local Fn_req = math.max(15.0, math.min(95.0, F_b + dewEx * 6.0 + wetEx * 0.45 + rainF * 4.0))
        local C_req = math.max(15.0, math.min(92.0, C_b + flowNorm * 4.0))
        local dR = math.abs(rotor - R_req)
        local dF = math.abs(fan - Fn_req)
        local dC = math.abs(feeder - C_req)
        effPenalty = math.max(0.0, math.min(25.0, math.max(0.0, dR - 6) * 0.24 + math.max(0.0, dF - 6) * 0.22 + math.max(0.0, dC - 6) * 0.28))
        clogRisk = math.min(1.5, (math.max(0.0, R_req - rotor - 8.0) / 28.0) * 0.90 + (math.max(0.0, Fn_req - fan - 8.0) / 28.0) * 0.85)
    else
        -- Cotton / fallback (no grain separation/cleaning loss)
        local dR = math.abs(rotor - R_b)
        local dC = math.abs(feeder - C_b)
        sepLossPct = 0.0
        clnLossPct = 0.0
        lossPenalty = 0.0
        effPenalty = math.max(0.0, math.min(25.0, math.max(0.0, dC - 8) * 0.28 + math.max(0.0, dR - 8) * 0.18))
        clogRisk = math.min(1.5, (math.max(0.0, R_b - rotor - 10.0) / 28.0) * 0.70 + (math.max(0.0, C_b - feeder - 10.0) / 28.0) * 0.65)
    end

    local grade = 0
    if hasQual then
        local gradeMoist = (isRoot or moistMode == "soil") and 0.0 or moistPct
        grade = RHM_CombineMemory.computeCropQualityGrade(impurityPct, crackedPct, gradeMoist, moistLim, ignoreMoist)
    end

    out = out or self._evalOut or {}
    self._evalOut = out
    out.sepLossPct = sepLossPct
    out.clnLossPct = clnLossPct
    out.tailingsPct = tailingsPct
    out.impurityPct = hasQual and impurityPct or 0.0
    out.crackedPct = hasQual and crackedPct or 0.0
    out.grainGrade = grade
    out.hasQualitySupport = hasQual
    out.effPenalty = effPenalty
    out.lossPenalty = lossPenalty
    out.sieveSpeedBonus = sieveSpeedBonus
    out.clogRisk = clogRisk
    return out
end

---EN: Fast O(1) analytical optimal settings solver for Tier 4 strategies (zero allocations).
---UA: Швидкий аналітичний розрахунок оптимальних налаштувань для стратегій Tier 4 (нуль алокацій).
function RHM_CombineMemory:computeOptimalForStrategy(cropName, context, strategy, outTable)
    cropName = cropName or self.currentCrop
    if not cropName then return nil end
    if self.machineType == "forage" and (cropName == "MAIZE" or cropName == "CORN") then
        cropName = "MAIZE_FORAGE"
    end
    local ctx = self:_fillLiveContext(context)
    local baseTemplate = self:_getDryBaseTemplate(cropName, ctx)
    if not baseTemplate then return nil end

    local strat = strategy or self.harvestStrategy or 1
    local canonUpper = (RHM_CombineSettingsDatabase.getCanonicalCropName and RHM_CombineSettingsDatabase:getCanonicalCropName(cropName)) or string.upper(tostring(cropName))
    local _, _, _, _, _, wetEx, dryEx, dewEx, rainF, weedF, slopeNorm, flowNorm, wearF, soilWetRatio, soilFrost, _
        = self:_readEnvScalars(canonUpper, baseTemplate, ctx)

    local mType = self.machineType
    local R_b = (baseTemplate.rotor and baseTemplate.rotor.optimal) or 50
    local C_b = (baseTemplate.feeder and baseTemplate.feeder.optimal) or (baseTemplate.concave and baseTemplate.concave.optimal) or 35
    local F_b = (baseTemplate.fan and baseTemplate.fan.optimal) or 60
    local U_b = (baseTemplate.upperSieve and baseTemplate.upperSieve.optimal) or 47
    local L_b = (baseTemplate.lowerSieve and baseTemplate.lowerSieve.optimal) or 28

    local out = outTable or self._optOut or {}
    if not outTable then self._optOut = out end

    local function cl(v)
        return math.max(5, math.min(95, math.floor(v + 0.5)))
    end

    if mType == "grain" then
        local dens = 0.75
        if RHM_UnitConverter and RHM_UnitConverter.getCropDensityKgPerLiter then
            dens = RHM_UnitConverter.getCropDensityKgPerLiter((ctx and ctx.fillType) or canonUpper) or 0.75
        end
        local rhmSpecQ = self.combine and self.combine.spec_rhm_Combine
        local hasStraw = (rhmSpecQ and rhmSpecQ.loadCalculator and rhmSpecQ.loadCalculator.lastCropHasStraw == true) or false
        local frag, buoy, chaffK, tough = 1.0, 1.0, 1.0, 1.0
        if RHM_CombineSettingsDatabase.getCropPhysicalPassport then
            frag, buoy, chaffK, tough = RHM_CombineSettingsDatabase:getCropPhysicalPassport(canonUpper, dens, hasStraw)
        end

        local I_req = (wetEx * 1.45 + dewEx * 6.5 + rainF * 4.5 + weedF * 4.0 + wearF * 6.0 - dryEx * 2.4) * tough
        local dC, dR
        if I_req >= 0 then
            dC = -math.min(3.5, (I_req * 0.35) / 0.85)
            dR = I_req + dC * 0.85
        else
            dC = math.min(6.0, (-I_req * 0.35) / 0.85)
            dR = I_req + dC * 0.85
        end

        local rotor = R_b + dR
        local feeder = C_b + dC
        if strat == RHM_CombineMemory.STRATEGY_PURITY then
            rotor = rotor - ((frag >= 1.25) and 2.5 or 1.5)
            feeder = feeder + 2.0
        elseif strat == RHM_CombineMemory.STRATEGY_THROUGHPUT then
            rotor = rotor + 2.5
            feeder = feeder - 1.0
        end
        rotor = math.max(5, math.min(95, rotor))
        feeder = math.max(5, math.min(95, feeder))

        local I_act = (rotor - R_b) - (feeder - C_b) * 0.85
        local extraChaff = math.max(0.0, I_act - I_req) * 0.35 * chaffK
        local fan = math.max(8.0, math.min(94.0, F_b + wetEx * 0.85 + dewEx * 3.5 + rainF * 3.0 + weedF * 7.5 + flowNorm * 3.0 + extraChaff * 0.35 - dryEx * 1.2))
        local upper = math.max(10.0, math.min(94.0, U_b + flowNorm * 4.5 + wetEx * 0.55 + weedF * 4.0 + slopeNorm * 3.5 + extraChaff * 0.18))
        local lower = math.max(6.0, math.min(90.0, L_b + flowNorm * 3.0 + wetEx * 0.35))

        if strat == RHM_CombineMemory.STRATEGY_PURITY then
            fan = fan + ((buoy >= 1.4) and 3.0 or 5.0)
            upper = upper - 1.5
            lower = lower - 4.0
        elseif strat == RHM_CombineMemory.STRATEGY_THROUGHPUT then
            fan = fan + 1.0
            upper = upper + 4.5
            lower = lower + 5.5
        end

        out.rotor = cl(rotor)
        out.feeder = cl(feeder)
        out.concave = out.feeder
        out.fan = cl(fan)
        out.upperSieve = cl(upper)
        out.lowerSieve = cl(lower)
    elseif mType == "root" then
        local soilSticky = math.max(0.0, (soilWetRatio - 0.30) / 0.70)
        local rotor = R_b + soilSticky * 8.0 + weedF * 6.0 - soilFrost * 6.0
        local fan = F_b + soilSticky * 10.0 + weedF * 8.0
        local feeder = C_b + flowNorm * 4.0 - soilSticky * 6.0
        if strat == RHM_CombineMemory.STRATEGY_PURITY then
            rotor = rotor - 3.0; fan = fan + 4.0
        elseif strat == RHM_CombineMemory.STRATEGY_THROUGHPUT then
            rotor = rotor + 2.0; fan = fan - 2.0; feeder = feeder + 3.0
        end
        out.rotor = cl(rotor); out.fan = cl(fan); out.feeder = cl(feeder); out.concave = out.feeder
    elseif mType == "grape" or mType == "olive" then
        local rotor = R_b + dewEx * 4.0 + rainF * 3.0
        local feeder = C_b + flowNorm * 4.0
        local fan = F_b + weedF * 5.0 + dewEx * 3.0
        if strat == RHM_CombineMemory.STRATEGY_PURITY then
            rotor = rotor - 3.0; fan = fan + 4.0
        elseif strat == RHM_CombineMemory.STRATEGY_THROUGHPUT then
            rotor = rotor + 3.0; fan = fan - 2.0; feeder = feeder + 3.0
        end
        out.rotor = cl(rotor); out.fan = cl(fan); out.feeder = cl(feeder); out.concave = out.feeder
    elseif mType == "forage" then
        out.rotor = cl(R_b + dewEx * 5.0 + wetEx * 0.35 + rainF * 4.0)
        out.fan = cl(F_b + dewEx * 6.0 + wetEx * 0.45 + rainF * 4.0)
        out.feeder = cl(C_b + flowNorm * 4.0)
        out.concave = out.feeder
    else
        out.rotor = cl(R_b); out.fan = cl(F_b); out.feeder = cl(C_b); out.concave = out.feeder
    end
    return out
end

-- Evaluates current settings via the coupled 2-stage model (zero allocations on hot path).
function RHM_CombineMemory:checkSettingsForCrop(cropName, context, returnWarnings)
    if not cropName then
        return 0, 0, returnWarnings and {} or nil
    end
    if self.machineType == "forage" and (cropName == "MAIZE" or cropName == "CORN") then
        cropName = "MAIZE_FORAGE"
    end
    local ctx = self:_fillLiveContext(context)
    local res = self:_evaluateCoupled(cropName, self.currentSettings, ctx, self._evalOut)
    if not res then
        return 0, 0, returnWarnings and {} or nil
    end

    self.settingsClogRisk = res.clogRisk
    self.sepLossPct = res.sepLossPct
    self.clnLossPct = res.clnLossPct
    self.tailingsRatio = res.tailingsPct
    self.sieveSpeedBonus = res.sieveSpeedBonus
    self.hasQualitySupport = res.hasQualitySupport
    self.instantImpurityPct = res.impurityPct
    self.instantCrackedPct = res.crackedPct
    self.instantGrainGrade = res.grainGrade

    local warnings = nil
    if returnWarnings then
        warnings = {}
        local opt = self:computeOptimalForStrategy(cropName, ctx, self.harvestStrategy or 1)
        if opt then
            local activeParamsList = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
            for _, param in ipairs(activeParamsList) do
                local cur = self.currentSettings[param]
                local target = opt[param]
                if cur ~= nil and target ~= nil then
                    local dev = math.abs(cur - target)
                    if dev > 6 then
                        table.insert(warnings, {
                            param = param,
                            current = cur,
                            optimal = target,
                            deviation = dev,
                            penalty = (dev - 6) * 0.25,
                        })
                    end
                end
            end
        end
    end

    return res.effPenalty, res.lossPenalty, warnings
end

RHM_CombineMemory.evaluateCalibration = RHM_CombineMemory.checkSettingsForCrop

---EN: Zero-allocation Tier 3+ live Advisor using +-5% coupled directional probes.
---    Returns top 1-2 parameter adjustments (dir = +1 or -1) and concise root-cause advice.
---UA: Живий радник Tier 3+ без алокацій: +-5% зондування пов'язаної фізики.
---    Повертає 1-2 головні підказки напрямку (+1/-1) та коротку причину.
function RHM_CombineMemory:computeAdvisorHints(cropName, context)
    cropName = cropName or self.currentCrop
    if not cropName then return nil end
    if self.machineType == "forage" and (cropName == "MAIZE" or cropName == "CORN") then
        cropName = "MAIZE_FORAGE"
    end
    local ctx = self:_fillLiveContext(context)
    self._advTmpS = self._advTmpS or {}
    self._advRes = self._advRes or { dirs = {}, gains = {}, msgKey = "rhm_adv_optimal", msgFallback = "Balanced", topCount = 0 }
    local adv = self._advRes
    for k, _ in pairs(adv.dirs) do adv.dirs[k] = nil end
    for k, _ in pairs(adv.gains) do adv.gains[k] = nil end
    adv.topCount = 0

    local cur = self.currentSettings or {}
    local activeParams = RHM_CombineSettingsDatabase:getParamsForMachineType(self.machineType)
    local tmpS = self._advTmpS
    for _, p in ipairs(activeParams) do tmpS[p] = cur[p] end
    tmpS.concave = tmpS.feeder

    local strat = self.harvestStrategy or RHM_CombineMemory.STRATEGY_BALANCED
    local stratOpt = self:computeOptimalForStrategy(cropName, ctx, strat)

    local function scoreEval(r)
        if not r then return 0.0 end
        if strat == RHM_CombineMemory.STRATEGY_PURITY then
            return r.sepLossPct * 1.4 + r.clnLossPct * 1.4
                + math.max(0.0, r.impurityPct - 1.0) * 2.2
                + math.max(0.0, r.crackedPct - 1.0) * 2.2
                + math.max(0.0, r.tailingsPct - 22.0) * 0.08
                + r.effPenalty * 0.18
        elseif strat == RHM_CombineMemory.STRATEGY_THROUGHPUT then
            return r.sepLossPct * 2.0 + r.clnLossPct * 2.0
                + math.max(0.0, r.impurityPct - 1.5) * 0.9
                + math.max(0.0, r.crackedPct - 1.8) * 0.9
                + math.max(0.0, r.tailingsPct - 22.0) * 0.14
                + r.effPenalty * 0.45
                - (r.sieveSpeedBonus or 0.0) * 6.0
        end
        return r.sepLossPct * 2.4 + r.clnLossPct * 2.4
            + math.max(0.0, r.impurityPct - 1.5) * 1.1
            + math.max(0.0, r.crackedPct - 1.8) * 1.1
            + math.max(0.0, r.tailingsPct - 22.0) * 0.08
            + r.effPenalty * 0.22
    end

    self._advEvalBuf = self._advEvalBuf or {}
    local baseEval = self:_evaluateCoupled(cropName, tmpS, ctx, self._advEvalBuf)
    if not baseEval then return adv end
    local baseScore = scoreEval(baseEval)
    local best1Param, best1Gain, best1Dir = nil, 0.25, 0
    local best2Param, best2Gain, best2Dir = nil, 0.25, 0

    for _, p in ipairs(activeParams) do
        local orig = tmpS[p] or 50
        local tgt = stratOpt and stratOpt[p] or nil
        if tgt == nil or math.abs(orig - tgt) > 2 then
            tmpS[p] = math.min(95, orig + 5)
            if p == "feeder" then tmpS.concave = tmpS[p] end
            local upR = self:_evaluateCoupled(cropName, tmpS, ctx, self._advEvalBuf)
            local gUp = baseScore - scoreEval(upR)

            tmpS[p] = math.max(5, orig - 5)
            if p == "feeder" then tmpS.concave = tmpS[p] end
            local dnR = self:_evaluateCoupled(cropName, tmpS, ctx, self._advEvalBuf)
            local gDn = baseScore - scoreEval(dnR)

            tmpS[p] = orig
            if p == "feeder" then tmpS.concave = orig end

            local dir, gain = 0, 0.0
            if gUp >= gDn and gUp > 0.25 then
                dir, gain = 1, gUp
            elseif gDn > gUp and gDn > 0.25 then
                dir, gain = -1, gDn
            end
            if tgt ~= nil and ((dir > 0 and tgt < orig - 2) or (dir < 0 and tgt > orig + 2)) then
                dir, gain = 0, 0.0
            end
            if dir ~= 0 then
                if gain > best1Gain then
                    best2Param, best2Gain, best2Dir = best1Param, best1Gain, best1Dir
                    best1Param, best1Gain, best1Dir = p, gain, dir
                elseif gain > best2Gain then
                    best2Param, best2Gain, best2Dir = p, gain, dir
                end
            end
        end
    end

    if best1Param then
        adv.dirs[best1Param] = best1Dir
        adv.gains[best1Param] = best1Gain
        adv.topCount = 1
    end
    if best2Param then
        adv.dirs[best2Param] = best2Dir
        adv.gains[best2Param] = best2Gain
        adv.topCount = 2
    end

    -- Root-cause advice key tailored by machine type
    local mType = self.machineType
    if not best1Param then
        adv.msgKey = "rhm_adv_optimal"
        adv.msgFallback = "Settings balanced for current field"
    elseif mType == "root" then
        if best1Param == "fan" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_root_fan_up" or "rhm_adv_root_fan_dn"
            adv.msgFallback = (best1Dir > 0) and "Dirt tare high: raise airflow" or "Excess loss: reduce airflow"
        elseif best1Param == "rotor" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_root_rot_up" or "rhm_adv_root_rot_dn"
            adv.msgFallback = (best1Dir > 0) and "Dirty tubers: speed up rollers" or "Bruising high: slow rollers"
        else
            adv.msgKey = (best1Dir > 0) and "rhm_adv_root_fdr_up" or "rhm_adv_root_fdr_dn"
            adv.msgFallback = (best1Dir > 0) and "Increase intake flow" or "Reduce intake speed"
        end
    elseif mType == "grape" or mType == "olive" then
        if best1Param == "rotor" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_spec_rot_up" or "rhm_adv_spec_rot_dn"
            adv.msgFallback = (best1Dir > 0) and "Unpicked fruit: raise shaker" or "Bruised fruit: soften shaker"
        elseif best1Param == "fan" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_spec_fan_up" or "rhm_adv_spec_fan_dn"
            adv.msgFallback = (best1Dir > 0) and "Leaves high: raise extractor fan" or "Fruit blowout: lower fan"
        else
            adv.msgKey = (best1Dir > 0) and "rhm_adv_spec_fdr_up" or "rhm_adv_spec_fdr_dn"
            adv.msgFallback = (best1Dir > 0) and "Raise conveyor speed" or "Slow conveyor speed"
        end
    elseif mType == "forage" then
        adv.msgKey = (best1Dir > 0) and "rhm_adv_forage_up" or "rhm_adv_forage_dn"
        adv.msgFallback = (best1Dir > 0) and "Raise speed for current biomass" or "Lower speed to save power"
    else
        -- Grain
        if best1Param == "fan" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_fan_up" or "rhm_adv_fan_dn"
            adv.msgFallback = (best1Dir > 0) and "Chaff/trash high: raise fan" or "Blowout loss: lower fan"
        elseif best1Param == "rotor" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_rot_up" or "rhm_adv_rot_dn"
            adv.msgFallback = (best1Dir > 0) and "Under-threshed: raise rotor" or "Cracked grain: lower rotor"
        elseif best1Param == "feeder" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_conc_up" or "rhm_adv_conc_dn"
            adv.msgFallback = (best1Dir > 0) and "Pinched grain: widen concave" or "Unthreshed heads: tighten concave"
        elseif best1Param == "upperSieve" then
            adv.msgKey = (best1Dir > 0) and "rhm_adv_up_open" or "rhm_adv_up_close"
            adv.msgFallback = (best1Dir > 0) and "Shoe spill: open upper sieve" or "High tailings: close upper sieve"
        else
            adv.msgKey = (best1Dir > 0) and "rhm_adv_lo_open" or "rhm_adv_lo_close"
            adv.msgFallback = (best1Dir > 0) and "Tailings high: open lower sieve" or "Impurity high: close lower sieve"
        end
    end
    return adv
end

---EN: Evaluates physical subsystem symptom diagnostics for SEPARATION and CLEANING.
---UA: Оцінює фізичну діагностику вузлів SEPARATION та CLEANING.
function RHM_CombineMemory:getSubsystemDiagnostics(cropName, context)
    cropName = cropName or self.currentCrop
    if not cropName then return nil end
    local ctx = self:_fillLiveContext(context)
    local res = self:_evaluateCoupled(cropName, self.currentSettings, ctx, self._evalOut)
    if not res then return nil end
    local adv = self:computeAdvisorHints(cropName, ctx)

    local function diagText(key, fallback)
        if g_i18n ~= nil and g_i18n.hasText ~= nil and g_i18n:hasText(key) then
            return g_i18n:getText(key)
        end
        return fallback
    end

    local sepSev = (res.sepLossPct >= 1.5) and 2 or ((res.sepLossPct >= 0.45) and 1 or 0)
    local clnSev = (res.clnLossPct >= 1.5 or res.tailingsPct >= 60) and 2 or ((res.clnLossPct >= 0.45 or res.tailingsPct >= 30) and 1 or 0)

    self._cachedDiagResult = self._cachedDiagResult or {}
    local out = self._cachedDiagResult
    out.sepSeverity = sepSev
    out.clnSeverity = clnSev
    if sepSev == 0 then
        out.sepStatus = diagText("rhm_diag_optimal", "OPTIMAL")
    elseif adv and (adv.dirs.rotor == 1 or adv.dirs.feeder == -1) then
        out.sepStatus = diagText("rhm_diag_sep_under", "UNDER-THRESH / SLUG RISK")
    elseif adv and (adv.dirs.rotor == -1 or adv.dirs.feeder == 1) then
        out.sepStatus = diagText("rhm_diag_sep_over", "OVER-SPEED / GRAIN CRACK")
    else
        out.sepStatus = diagText("rhm_diag_sep_wide", "SEP LOSS ELEVATED")
    end
    if clnSev == 0 then
        out.clnStatus = diagText("rhm_diag_optimal", "OPTIMAL")
    elseif adv and adv.dirs.fan == -1 then
        out.clnStatus = diagText("rhm_diag_cln_high_air", "HIGH AIRFLOW / BLOWOUT LOSS")
    elseif adv and adv.dirs.fan == 1 then
        out.clnStatus = diagText("rhm_diag_cln_low_air", "LOW AIRFLOW / CHAFF MAT")
    elseif adv and (adv.dirs.upperSieve == 1 or adv.dirs.lowerSieve == 1) then
        out.clnStatus = diagText("rhm_diag_cln_tight", "SIEVES TIGHT / TAILINGS OVERFLOW")
    else
        out.clnStatus = diagText("rhm_diag_cln_wide", "SIEVES WIDE / TRASH IN TANK")
    end
    return out
end

-- EN: Sets a single parameter value (0-100) and switches to MANUAL mode.
-- UA: Встановлює значення одного параметру (0-100) і перемикає в MANUAL режим.
