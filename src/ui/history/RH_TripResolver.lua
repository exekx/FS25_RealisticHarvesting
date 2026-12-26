-- EN: Shared active trip resolver for Shift+J Trip and Analytics frames.
--     When aggregateFleet=true (Analytics), combines all active fleet machine trips when player is not in a combine.
-- UA: Спільний резолвер активної сесії жнив для вкладок «Рейс» та «Аналітика» (Shift+J).
--     При aggregateFleet=true (Аналітика) агрегує всі активні рейси парку техніки, якщо гравець не в комбайні.

RH_TripResolver = {}

local function resolveActiveCombineAndFarm(targetCombine)
    local farmId = (RHM_Api and RHM_Api.getActiveFarmId and RHM_Api.getActiveFarmId()) or 1
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    local farm = tracker and tracker:getFarmData(farmId)
    local activeCombine = targetCombine
        or (RHM_HarvestTracker and RHM_HarvestTracker.findPlayerEnteredCombine and RHM_HarvestTracker.findPlayerEnteredCombine())

    if activeCombine and activeCombine.getOwnerFarmId then
        local cFarmId = activeCombine:getOwnerFarmId()
        if cFarmId and cFarmId ~= 0 and (not FarmManager or cFarmId ~= FarmManager.SPECTATOR_FARM_ID) then
            farmId = cFarmId
            farm = tracker and tracker:getFarmData(farmId)
        end
    end

    return activeCombine, farm, farmId
end

function RH_TripResolver.getActiveTrip(frame, aggregateFleet)
    local activeCombine, farm, farmId = resolveActiveCombineAndFarm(frame and frame.targetCombine)

    -- 1. If player is currently driving or sitting in a combine, track this specific combine
    if activeCombine then
        local trip = nil
        local machineKey = (RHM_HarvestTracker and RHM_HarvestTracker.getMachineKey
            and RHM_HarvestTracker.getMachineKey(activeCombine)) or activeCombine.configFileName or "Harvester"

        if activeCombine.spec_rhm_Combine and activeCombine.spec_rhm_Combine.trip then
            trip = activeCombine.spec_rhm_Combine.trip
        end

        if farm and farm.combineTrips and farm.combineTrips[machineKey] then
            if aggregateFleet or not trip then
                trip = farm.combineTrips[machineKey]
            end
        end

        if not aggregateFleet then
            if not trip and farm and farm.currentTrip and farm.currentTrip.lastMachineKey == machineKey then
                trip = farm.currentTrip
                farm.combineTrips = farm.combineTrips or {}
                farm.combineTrips[machineKey] = farm.currentTrip
            end

            if not trip then
                trip = {
                    fieldId = 0,
                    isContract = false,
                    cropName = "--",
                    fillTypeIndex = FillType.UNKNOWN,
                    harvestedAreaHa = 0,
                    harvestedLiters = 0,
                    harvestedMassKg = 0,
                    lostLiters = 0,
                    lossMoney = 0,
                    sessionDuration = 0,
                    avgSpeedSum = 0,
                    avgSpeedCount = 0,
                    avgLoadSum = 0,
                    avgLoadCount = 0,
                    qualityImpSum = 0,
                    qualityCrkSum = 0,
                    qualityVolL = 0,
                    qualityWetExSum = 0,
                    efficiencyRank = RHM_HarvestTracker.RANK_A,
                    reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                    isActive = false,
                }
                if farm then
                    farm.combineTrips = farm.combineTrips or {}
                    farm.combineTrips[machineKey] = trip
                end
            end

            if activeCombine.spec_rhm_Combine then
                activeCombine.spec_rhm_Combine.trip = trip
            end
            return trip, activeCombine, farmId
        end

        if trip then
            return trip, activeCombine, farmId
        end
    end

    -- 2. Not in a combine: either aggregate fleet trips (Analytics) or pick first active combine (Trip)
    if farm and farm.combineTrips then
        if aggregateFleet then
            local agg = nil
            for _, mTrip in pairs(farm.combineTrips) do
                if mTrip.isActive or (mTrip.sessionDuration and mTrip.sessionDuration > 0)
                    or (mTrip.harvestedLiters and mTrip.harvestedLiters > 0) then
                    if not agg then
                        agg = {
                            harvestedLiters = 0,
                            lostLiters = 0,
                            lossMoney = 0,
                            sessionDuration = 0,
                            reasons = { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 },
                        }
                    end
                    agg.harvestedLiters = agg.harvestedLiters + (mTrip.harvestedLiters or 0)
                    agg.lostLiters = agg.lostLiters + (mTrip.lostLiters or 0)
                    agg.lossMoney = agg.lossMoney + (mTrip.lossMoney or 0)
                    agg.sessionDuration = agg.sessionDuration + (mTrip.sessionDuration or 0)
                    if mTrip.reasons then
                        agg.reasons.speed = agg.reasons.speed + (mTrip.reasons.speed or 0)
                        agg.reasons.settings = agg.reasons.settings + (mTrip.reasons.settings or 0)
                        agg.reasons.moisture = agg.reasons.moisture + (mTrip.reasons.moisture or 0)
                        agg.reasons.wear = agg.reasons.wear + (mTrip.reasons.wear or 0)
                        agg.reasons.slope = agg.reasons.slope + (mTrip.reasons.slope or 0)
                    end
                end
            end
            if agg then
                local bio = (agg.harvestedLiters or 0) + (agg.lostLiters or 0)
                local lossPct = (bio > 0) and (((agg.lostLiters or 0) / bio) * 100.0) or 0
                agg.efficiencyRank = (RHM_HarvestTracker and RHM_HarvestTracker.calculateEfficiencyRank)
                    and RHM_HarvestTracker.calculateEfficiencyRank(lossPct) or "A"
                return agg, nil, farmId
            end
        else
            for machineKey, mTrip in pairs(farm.combineTrips) do
                if mTrip.isActive or (mTrip.sessionDuration and mTrip.sessionDuration > 0)
                    or (mTrip.harvestedLiters and mTrip.harvestedLiters > 0) then
                    mTrip.lastMachineKey = machineKey
                    return mTrip, nil, farmId
                end
            end
        end
    end

    -- 3. Fallback to farm's combined trip
    if farm and farm.currentTrip then
        return farm.currentTrip, nil, farmId
    end

    return nil, nil, farmId
end
