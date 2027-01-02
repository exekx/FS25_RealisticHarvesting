-- EN: GIANTS Engine 10 global hooks for grain/root/specialty quality tracking & elevator pricing.
--     Covers Dischargeable, PlaceableTrainSystem, Storage, LoadingStation/BuyingStation, SellingStation.
-- UA: Глобальні хуки GIANTS Engine 10 для відстеження якості зерна/коренеплодів та тарифів елеватора.

RH_GrainQualityHooks = {}

local makeStorageKey = RH_GrainQualityManager.makeStorageKey
local getNetObjId = RH_VehicleUtil.getNetObjId
local function hasExternalMoistureProvider()
    return RH_GrainQualityManager.hasExternalMoistureProvider()
end

function RH_GrainQualityManager.installGlobalHooks()
    if RH_GrainQualityManager._hooksInstalled then
        return
    end
    RH_GrainQualityManager._hooksInstalled = true

    -- 1. Bulk transfer: vehicle -> vehicle / silo / unload trigger / selling station
    if Dischargeable ~= nil and Dischargeable.dischargeToObject ~= nil then
        Dischargeable.dischargeToObject = Utils.overwrittenFunction(
            Dischargeable.dischargeToObject,
            function(self, superFunc, dischargeNode, emptyLiters, object, targetFillUnitIndex)
                local mgr = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager
                if not self.isServer or mgr == nil or not mgr.isMissionReady then
                    return superFunc(self, dischargeNode, emptyLiters, object, targetFillUnitIndex)
                end
                local qMode = mgr:getQualityMode()

                local srcFuIdx = (dischargeNode ~= nil and dischargeNode.fillUnitIndex) or 1
                local srcFillType = (self.getFillUnitFillType ~= nil and self:getFillUnitFillType(srcFuIdx)) or 0
                local isCombineSrc = (self.spec_rh_Combine ~= nil)
                local hasBatch = false
                local srcMoist = 0.0
                local srcImp = 0.0
                local srcCrk = 0.0
                local srcContract = 0.0
                local srcMType = nil

                if qMode > 1 then
                    if isCombineSrc then
                        local cSpec = self.spec_rh_Combine
                        local resolvedMType = RH_GrainQualityManager.resolveQualityMachineType(srcFillType)
                        if resolvedMType ~= nil and (cSpec.data == nil or cSpec.data.hasQualitySupport ~= false) then
                            hasBatch = true
                            srcMType = resolvedMType
                            if resolvedMType == "root" or (cSpec.data ~= nil and cSpec.data.moistureMode == "soil") then
                                srcMoist = 0.0
                            else
                                srcMoist = (cSpec.tankMoisturePct ~= nil and cSpec.tankMoisturePct > 0.1) and cSpec.tankMoisturePct
                                    or ((cSpec.data ~= nil and cSpec.data.moisture) or 0.0)
                            end
                            if cSpec.tankImpurityPct ~= nil then
                                srcImp = cSpec.tankImpurityPct
                                srcCrk = cSpec.tankCrackedPct or RH_GrainQualityManager.STD_CRACKED
                            elseif cSpec.data ~= nil and (cSpec.data.impurityPct or 0) > 0.01 then
                                srcImp = cSpec.data.impurityPct
                                srcCrk = cSpec.data.crackedPct or RH_GrainQualityManager.STD_CRACKED
                            else
                                srcImp = RH_GrainQualityManager.STD_IMPURITY
                                srcCrk = RH_GrainQualityManager.STD_CRACKED
                            end
                            srcContract = cSpec.tankContractRatio or 0.0
                        end
                    else
                        local b = mgr:getVehicleBatch(self.uniqueId, srcFuIdx)
                        if b ~= nil and (b.fillType or 0) > 0 then
                            hasBatch = true
                            srcMType = b.machineType or RH_GrainQualityManager.resolveQualityMachineType(b.fillType) or "grain"
                            srcMoist = (srcMType == "root") and 0.0 or (b.moisture or 0.0)
                            srcImp = b.impurity or 0.0
                            srcCrk = b.cracked or 0.0
                            srcContract = b.contractRatio or 0.0
                            if srcFillType <= 0 then
                                srcFillType = b.fillType
                            end
                        end
                    end
                elseif (not isCombineSrc) and object ~= nil and object.isa ~= nil and Vehicle ~= nil and object:isa(Vehicle) then
                    -- Quality mode Off (1): still propagate trailer->trailer moisture cleanly
                    local ms = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
                    local oldSrcM = (ms ~= nil and ms.getContainerMoisture ~= nil and self.uniqueId ~= nil) and ms:getContainerMoisture(self.uniqueId) or self.rhStoredMoisturePct
                    if oldSrcM ~= nil and oldSrcM > 0.1 then
                        srcMoist = oldSrcM
                        srcMType = RH_GrainQualityManager.resolveQualityMachineType(srcFillType) or "grain"
                    end
                end

                local isVehicleTarget = (object ~= nil and object.isa ~= nil and Vehicle ~= nil and object:isa(Vehicle))
                local prevTargetFill = 0.0
                local prevTargetFt = 0
                local pushedStack = false

                if isVehicleTarget then
                    if targetFillUnitIndex ~= nil and object.getFillUnitFillLevel ~= nil then
                        prevTargetFill = math.max(0.0, object:getFillUnitFillLevel(targetFillUnitIndex) or 0.0)
                    end
                    if targetFillUnitIndex ~= nil and object.getFillUnitFillType ~= nil then
                        prevTargetFt = object:getFillUnitFillType(targetFillUnitIndex) or 0
                    end
                elseif mgr._dischargeStackTop < 8 then
                    mgr._dischargeStackTop = mgr._dischargeStackTop + 1
                    local slot = mgr._dischargeStack[mgr._dischargeStackTop]
                    slot.active = true
                    slot.hasBatch = hasBatch
                    slot.fillType = srcFillType
                    slot.moisture = srcMoist
                    slot.impurity = srcImp
                    slot.cracked = srcCrk
                    slot.contractRatio = srcContract
                    slot.machineType = srcMType or "grain"
                    pushedStack = true
                end

                local dischargedLiters = superFunc(self, dischargeNode, emptyLiters, object, targetFillUnitIndex)

                if pushedStack then
                    local slot = mgr._dischargeStack[mgr._dischargeStackTop]
                    slot.active = false
                    slot.hasBatch = false
                    mgr._dischargeStackTop = mgr._dischargeStackTop - 1
                end

                local transferred = math.abs(dischargedLiters or 0)
                if isVehicleTarget and transferred > 0.01 and (hasBatch or ((not isCombineSrc) and (srcMoist or 0) > 0.1)) then
                    local incomingFt = srcFillType
                    if targetFillUnitIndex ~= nil and object.getFillUnitFillType ~= nil then
                        local tft = object:getFillUnitFillType(targetFillUnitIndex)
                        if tft ~= nil and tft ~= FillType.UNKNOWN and tft > 0 then
                            incomingFt = tft
                        end
                    end
                    if prevTargetFt ~= 0 and prevTargetFt ~= FillType.UNKNOWN and prevTargetFt ~= incomingFt then
                        prevTargetFill = 0.0
                    end

                    local blended = nil
                    if hasBatch then
                        blended = mgr:blendIntoVehicle(
                            object, targetFillUnitIndex, incomingFt, prevTargetFill, transferred,
                            srcMoist, srcImp, srcCrk, srcContract, srcMType
                        )
                    end

                    -- Combine->trailer moisture is owned by RH_Combine:dischargeToObject;
                    -- mirror trailer->trailer / auger-wagon->trailer moisture here without double-blending.
                    local propMoist = (blended ~= nil and blended.moisture) or srcMoist
                    if (not isCombineSrc) and (propMoist or 0) > 0.1 and srcMType ~= "root" then
                        local ms = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
                        if ms ~= nil and ms.setContainerMoisture ~= nil and type(object.uniqueId) == "string" and object.uniqueId ~= "" then
                            local now = (g_currentMission and g_currentMission.time) or g_time or 0
                            local lastSyncVal = object._rhLastMoistSyncVal
                            local lastSyncTime = object._rhLastMoistSyncTime or 0
                            local shouldBroadcast = (g_server ~= nil) and (
                                lastSyncVal == nil
                                or math.abs(propMoist - lastSyncVal) >= 0.25
                                or (now - lastSyncTime) >= 1500
                            )
                            ms:setContainerMoisture(object.uniqueId, propMoist, incomingFt, shouldBroadcast, object)
                            if shouldBroadcast then
                                object._rhLastMoistSyncVal = propMoist
                                object._rhLastMoistSyncTime = now
                            end
                        end
                    end
                end

                if (not isCombineSrc) and self.getFillUnitFillLevel ~= nil
                    and (self:getFillUnitFillLevel(srcFuIdx) or 0) <= 1.0 then
                    mgr:clearVehicleBatch(self.uniqueId, srcFuIdx, true, self)
                end

                return dischargedLiters
            end
        )
    end

    if Dischargeable ~= nil and Dischargeable.dischargeToGround ~= nil then
        Dischargeable.dischargeToGround = Utils.appendedFunction(
            Dischargeable.dischargeToGround,
            function(self, dischargeNode)
                local mgr = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager
                if not self.isServer or mgr == nil or self.spec_rh_Combine ~= nil then
                    return
                end
                local srcFuIdx = (dischargeNode ~= nil and dischargeNode.fillUnitIndex) or 1
                if self.getFillUnitFillLevel ~= nil and (self:getFillUnitFillLevel(srcFuIdx) or 0) <= 1.0 then
                    mgr:clearVehicleBatch(self.uniqueId, srcFuIdx, true, self)
                end
            end
        )
    end

    -- 2. Off-map train sales
    if PlaceableTrainSystem ~= nil and PlaceableTrainSystem.sellGoods ~= nil then
        PlaceableTrainSystem.sellGoods = Utils.overwrittenFunction(
            PlaceableTrainSystem.sellGoods,
            function(self, superFunc)
                local mgr = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager
                if not self.isServer or mgr == nil or not mgr.isMissionReady or mgr:getQualityMode() <= 1 then
                    return superFunc(self)
                end

                local batches = mgr._trainSaleBatches
                for _, slot in pairs(batches) do
                    slot.liters = 0.0
                    slot.sumMoist = 0.0
                    slot.sumMoistLiters = 0.0
                    slot.sumImp = 0.0
                    slot.sumCrk = 0.0
                    slot.sumContract = 0.0
                end

                local spec = self.spec_trainSystem
                if spec ~= nil and spec.railroadVehicles ~= nil then
                    for _, wagon in ipairs(spec.railroadVehicles) do
                        if wagon ~= nil and wagon.getFillUnits ~= nil then
                            local fus = wagon:getFillUnits()
                            for fuIdx, fu in ipairs(fus) do
                                if fu ~= nil and (fu.fillLevel or 0) > 0.01 then
                                    local ft = fu.fillType
                                    local mTypeW = RH_GrainQualityManager.resolveQualityMachineType(ft)
                                    if mTypeW ~= nil then
                                        local b = mgr:getVehicleBatch(wagon.uniqueId, fuIdx)
                                        local slot = batches[ft]
                                        if slot == nil then
                                            slot = {
                                                liters = 0.0, sumMoist = 0.0, sumMoistLiters = 0.0,
                                                sumImp = 0.0, sumCrk = 0.0, sumContract = 0.0,
                                                machineType = mTypeW,
                                            }
                                            batches[ft] = slot
                                        end
                                        local l = fu.fillLevel
                                        slot.liters = slot.liters + l
                                        if b ~= nil then
                                            slot.sumImp = slot.sumImp + (b.impurity or RH_GrainQualityManager.STD_IMPURITY) * l
                                            slot.sumCrk = slot.sumCrk + (b.cracked or RH_GrainQualityManager.STD_CRACKED) * l
                                            slot.sumContract = slot.sumContract + (b.contractRatio or 0.0) * l
                                            slot.machineType = b.machineType or slot.machineType
                                            if mTypeW ~= "root" and (b.moisture or 0.0) > 0.1 then
                                                slot.sumMoist = slot.sumMoist + b.moisture * l
                                                slot.sumMoistLiters = slot.sumMoistLiters + l
                                            end
                                        else
                                            slot.sumImp = slot.sumImp + RH_GrainQualityManager.STD_IMPURITY * l
                                            slot.sumCrk = slot.sumCrk + RH_GrainQualityManager.STD_CRACKED * l
                                        end
                                    end
                                end
                            end
                        end
                    end
                end

                mgr._trainSaleActive = true
                local res = superFunc(self)
                mgr._trainSaleActive = false

                if spec ~= nil and spec.railroadVehicles ~= nil then
                    for _, wagon in ipairs(spec.railroadVehicles) do
                        if wagon ~= nil and wagon.getFillUnits ~= nil then
                            local fus = wagon:getFillUnits()
                            for fuIdx, fu in ipairs(fus) do
                                if fu ~= nil and (fu.fillLevel or 0) <= 1.0 then
                                    mgr:clearVehicleBatch(wagon.uniqueId, fuIdx, true, wagon)
                                end
                            end
                        end
                    end
                end

                return res
            end
        )
    end

    -- 3. Silo / Production / Extension Storage tracking
    if Storage ~= nil and Storage.setFillLevel ~= nil then
        Storage.setFillLevel = Utils.overwrittenFunction(
            Storage.setFillLevel,
            function(self, superFunc, fillLevel, fillType, fillInfo)
                local mgr = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager
                if not self.isServer or mgr == nil or not mgr.isMissionReady then
                    return superFunc(self, fillLevel, fillType, fillInfo)
                end

                local prevFill = (self.getFillLevel ~= nil and self:getFillLevel(fillType)) or 0.0
                superFunc(self, fillLevel, fillType, fillInfo)
                local newFill = (self.getFillLevel ~= nil and self:getFillLevel(fillType)) or 0.0
                local delta = newFill - prevFill
                if math.abs(delta) <= 0.01 then
                    return
                end

                if mgr:getQualityMode() <= 1 then
                    if newFill <= 0.5 then
                        local sKeyOff = mgr:resolveStorageKey(self)
                        if sKeyOff ~= nil then
                            local kOff = makeStorageKey(sKeyOff, fillType)
                            if mgr.storageBatches[kOff] ~= nil then
                                mgr.storageBatches[kOff] = nil
                                local netIdOff = getNetObjId(self)
                                if g_server ~= nil and RH_ContainerQualityEvent ~= nil and netIdOff ~= nil and netIdOff > 0 then
                                    g_server:broadcastEvent(RH_ContainerQualityEvent.new(netIdOff, 0, fillType, -1.0, 0, 0, 1), false)
                                end
                            end
                        end
                    end
                    return
                end

                local mType = RH_GrainQualityManager.resolveQualityMachineType(fillType)
                if mType == nil then
                    return
                end

                local sKey = mgr:resolveStorageKey(self)
                if sKey == nil then
                    return
                end

                if delta > 0.01 then
                    local top = (mgr._dischargeStackTop > 0) and mgr._dischargeStack[mgr._dischargeStackTop] or nil
                    if top ~= nil and top.hasBatch and (top.fillType == 0 or top.fillType == fillType) then
                        mgr:blendIntoStorage(
                            sKey, fillType, prevFill, delta,
                            top.moisture, top.impurity, top.cracked, top.contractRatio, top.machineType, self
                        )
                        top.consumed = true
                    else
                        -- Refill/purchase without an active discharge uses clean Standard Class 2 baseline
                        mgr:blendIntoStorage(
                            sKey, fillType, prevFill, delta,
                            0.0, RH_GrainQualityManager.STD_IMPURITY, RH_GrainQualityManager.STD_CRACKED, 0.0, mType, self
                        )
                    end
                else
                    local removed = math.abs(delta)
                    local accum = mgr._loadAccum
                    if accum.active and (accum.fillType == 0 or accum.fillType == fillType) then
                        local b = mgr.storageBatches[makeStorageKey(sKey, fillType)]
                        accum.totalLiters = accum.totalLiters + removed
                        accum.machineType = (b and b.machineType) or mType
                        if b ~= nil then
                            accum.hasKnown = true
                            accum.sumImp = accum.sumImp + (b.impurity or 0.0) * removed
                            accum.sumCrk = accum.sumCrk + (b.cracked or 0.0) * removed
                            accum.sumContract = accum.sumContract + (b.contractRatio or 0.0) * removed
                            if (b.moisture or 0.0) > 0.1 then
                                accum.sumMoist = accum.sumMoist + b.moisture * removed
                                accum.sumMoistLiters = accum.sumMoistLiters + removed
                            end
                        else
                            accum.sumImp = accum.sumImp + RH_GrainQualityManager.STD_IMPURITY * removed
                            accum.sumCrk = accum.sumCrk + RH_GrainQualityManager.STD_CRACKED * removed
                        end
                    end

                    if newFill <= 0.5 then
                        local kRem = makeStorageKey(sKey, fillType)
                        if mgr.storageBatches[kRem] ~= nil then
                            mgr.storageBatches[kRem] = nil
                            local netIdRem = getNetObjId(self)
                            if g_server ~= nil and RH_ContainerQualityEvent ~= nil and netIdRem ~= nil and netIdRem > 0 then
                                g_server:broadcastEvent(RH_ContainerQualityEvent.new(netIdRem, 0, fillType, -1.0, 0, 0, 1), false)
                            end
                        end
                    end
                end
            end
        )
    end

    if Storage ~= nil and Storage.empty ~= nil then
        Storage.empty = Utils.appendedFunction(
            Storage.empty,
            function(self)
                local mgr = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager
                if self.isServer and mgr ~= nil then
                    local sKey = mgr.storageKeyCache[self]
                    if sKey ~= nil then
                        mgr:clearStorageEntries(sKey, self)
                    end
                end
            end
        )
    end

    if Storage ~= nil and Storage.delete ~= nil then
        Storage.delete = Utils.prependedFunction(
            Storage.delete,
            function(self)
                local mgr = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager
                if mgr ~= nil then
                    local sKey = mgr.storageKeyCache[self]
                    if sKey ~= nil then
                        mgr:clearStorageEntries(sKey, self)
                        mgr.storageKeyCache[self] = nil
                        mgr.storageByKey[sKey] = nil
                    end
                end
            end
        )
    end

    -- 4. Loading from Silo / Multi-Extension Storage / BuyingStation
    local function wrapLoadingStationAdd(cls)
        if cls == nil or cls.addFillLevelToFillableObject == nil then
            return
        end
        cls.addFillLevelToFillableObject = Utils.overwrittenFunction(
            cls.addFillLevelToFillableObject,
            function(self, superFunc, fillableObject, fillUnitIndex, fillTypeIndex, fillDelta, fillInfo, toolType)
                local mgr = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager
                if not self.isServer or mgr == nil or not mgr.isMissionReady or mgr:getQualityMode() <= 1 or fillableObject == nil then
                    return superFunc(self, fillableObject, fillUnitIndex, fillTypeIndex, fillDelta, fillInfo, toolType)
                end

                local prevFill = 0.0
                local prevFt = 0
                if fillUnitIndex ~= nil and fillableObject.getFillUnitFillLevel ~= nil then
                    prevFill = math.max(0.0, fillableObject:getFillUnitFillLevel(fillUnitIndex) or 0.0)
                end
                if fillUnitIndex ~= nil and fillableObject.getFillUnitFillType ~= nil then
                    prevFt = fillableObject:getFillUnitFillType(fillUnitIndex) or 0
                end

                local accum = mgr._loadAccum
                accum.active = true
                accum.fillType = fillTypeIndex or 0
                accum.totalLiters = 0.0
                accum.sumMoist = 0.0
                accum.sumMoistLiters = 0.0
                accum.sumImp = 0.0
                accum.sumCrk = 0.0
                accum.sumContract = 0.0
                accum.machineType = "grain"
                accum.hasKnown = false

                local applied = superFunc(self, fillableObject, fillUnitIndex, fillTypeIndex, fillDelta, fillInfo, toolType)
                accum.active = false

                if (applied or 0) > 0.01 and type(fillableObject.uniqueId) == "string" and fillableObject.uniqueId ~= "" then
                    if prevFt ~= 0 and prevFt ~= FillType.UNKNOWN and prevFt ~= fillTypeIndex then
                        prevFill = 0.0
                    end
                    local mType = RH_GrainQualityManager.resolveQualityMachineType(fillTypeIndex)
                    if mType ~= nil then
                        if accum.totalLiters > 0.01 then
                            local tl = accum.totalLiters
                            local avgImp = accum.sumImp / tl
                            local avgCrk = accum.sumCrk / tl
                            local avgMoist = (accum.sumMoistLiters > 0.01) and (accum.sumMoist / accum.sumMoistLiters) or 0.0
                            local avgContract = accum.sumContract / tl
                            local blended = mgr:blendIntoVehicle(
                                fillableObject, fillUnitIndex, fillTypeIndex, prevFill, applied,
                                avgMoist, avgImp, avgCrk, avgContract, mType
                            )
                            if blended ~= nil and (blended.moisture or 0) > 0.1 and mType ~= "root" then
                                local ms = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
                                if ms ~= nil and ms.setContainerMoisture ~= nil then
                                    local now = (g_currentMission and g_currentMission.time) or g_time or 0
                                    local lastSyncVal = fillableObject._rhLastMoistSyncVal
                                    local lastSyncTime = fillableObject._rhLastMoistSyncTime or 0
                                    local shouldBroadcast = (g_server ~= nil) and (
                                        lastSyncVal == nil
                                        or math.abs(blended.moisture - lastSyncVal) >= 0.25
                                        or (now - lastSyncTime) >= 1500
                                    )
                                    ms:setContainerMoisture(fillableObject.uniqueId, blended.moisture, fillTypeIndex, shouldBroadcast, fillableObject)
                                    if shouldBroadcast then
                                        fillableObject._rhLastMoistSyncVal = blended.moisture
                                        fillableObject._rhLastMoistSyncTime = now
                                    end
                                end
                            end
                        elseif BuyingStation ~= nil and self.isa ~= nil and self:isa(BuyingStation) then
                            mgr:blendIntoVehicle(
                                fillableObject, fillUnitIndex, fillTypeIndex, prevFill, applied,
                                0.0, RH_GrainQualityManager.STD_IMPURITY, RH_GrainQualityManager.STD_CRACKED, 0.0, mType
                            )
                        end
                    end
                end

                return applied
            end
        )
    end
    wrapLoadingStationAdd(LoadingStation)
    if BuyingStation ~= nil and BuyingStation.addFillLevelToFillableObject ~= nil
        and (LoadingStation == nil or BuyingStation.addFillLevelToFillableObject ~= LoadingStation.addFillLevelToFillableObject) then
        wrapLoadingStationAdd(BuyingStation)
    end

    -- 5. Elevator grading bonus/deduction (composes cleanly with external SellingStation hooks)
    if SellingStation ~= nil and SellingStation.sellFillType ~= nil then
        SellingStation.sellFillType = Utils.overwrittenFunction(
            SellingStation.sellFillType,
            function(self, superFunc, farmId, fillDelta, fillTypeIndex, toolType, extraAttributes)
                local price = superFunc(self, farmId, fillDelta, fillTypeIndex, toolType, extraAttributes)
                local mgr = g_realisticHarvestManager and g_realisticHarvestManager.grainQualityManager
                if not self.isServer or mgr == nil or not mgr.isMissionReady then
                    return price
                end
                if mgr:getQualityMode() ~= 3 then
                    return price
                end
                if price == nil or price <= 0 or fillDelta == nil or fillDelta <= 0.001 then
                    return price
                end

                local mType = RH_GrainQualityManager.resolveQualityMachineType(fillTypeIndex)
                if mType == nil then
                    return price
                end

                local srcImp, srcCrk, srcMoist, srcContract, srcMType = nil, nil, 0.0, 0.0, mType
                local top = (mgr._dischargeStackTop > 0) and mgr._dischargeStack[mgr._dischargeStackTop] or nil
                if top ~= nil and top.hasBatch and (top.fillType == 0 or top.fillType == fillTypeIndex) then
                    srcImp = top.impurity
                    srcCrk = top.cracked
                    srcMoist = top.moisture
                    srcContract = top.contractRatio
                    srcMType = top.machineType or mType
                elseif mgr._trainSaleActive then
                    local slot = mgr._trainSaleBatches[fillTypeIndex]
                    if slot ~= nil and slot.liters > 0.01 then
                        srcImp = slot.sumImp / slot.liters
                        srcCrk = slot.sumCrk / slot.liters
                        srcMoist = (slot.sumMoistLiters > 0.01) and (slot.sumMoist / slot.sumMoistLiters) or 0.0
                        srcContract = slot.sumContract / slot.liters
                        srcMType = slot.machineType or mType
                    end
                end

                if srcImp == nil then
                    return price
                end

                -- 3-Layer Contract Protection (fillDelta untouched, price > 0 verified, active mission check + contractRatio while quota is open)
                if mgr:isActiveHarvestContractDelivery(farmId, self, fillTypeIndex) then
                    return price
                end
                local hasOpenContract = mgr:hasActiveHarvestContractForFillType(farmId, fillTypeIndex)
                local payableFraction = hasOpenContract
                    and math.max(0.0, math.min(1.0, 1.0 - (srcContract or 0.0)))
                    or 1.0
                if payableFraction <= 0.01 then
                    return price
                end

                local isMoistOn = not (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.enableMoisture == false)
                local isRootSale = (srcMType == "root")
                local ignoreMoisture = isRootSale or hasExternalMoistureProvider() or (not isMoistOn)
                local gradeMoist = isRootSale and 0.0 or srcMoist
                local ftName = (g_fillTypeManager and g_fillTypeManager.getFillTypeNameByIndex)
                    and g_fillTypeManager:getFillTypeNameByIndex(fillTypeIndex) or nil
                local moistLim = (RH_MoistureAdapter and RH_MoistureAdapter.getCropMoistureLimit)
                    and RH_MoistureAdapter.getCropMoistureLimit(ftName, fillTypeIndex, srcMType, false) or 14.5
                local _, priceMod = RH_CombineMemory.computeCropQualityGrade(
                    srcImp, srcCrk, gradeMoist, moistLim, ignoreMoisture
                )

                local deltaMoney = price * priceMod * payableFraction
                if math.abs(deltaMoney) >= 0.01 and g_currentMission ~= nil then
                    local mt = (deltaMoney >= 0) and mgr.moneyTypeBonus or mgr.moneyTypePenalty
                    if mt ~= nil then
                        g_currentMission:addMoney(deltaMoney, farmId, mt, true)
                    end
                end

                mgr:accumulateSale(
                    farmId, fillTypeIndex, fillDelta * payableFraction, price * payableFraction,
                    deltaMoney, srcImp, srcCrk, srcMoist, srcMType, ignoreMoisture
                )

                return price
            end
        )
    end
end

RH_GrainQualityHooks.installGlobalHooks = RH_GrainQualityManager.installGlobalHooks
