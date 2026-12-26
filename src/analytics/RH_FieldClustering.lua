-- EN: Merged-field cluster discovery, scanned component binding, and cluster management.
--     Legacy farmland distance/adjacency graph removed (superseded by RHM_FieldScanner).
-- UA: Кластеризація об'єднаних полів та прив'язка відсканованих компонентів.

RH_FieldClustering = {}

function RHM_HarvestTracker:getMasterFieldId(farmId, fieldId)
    if not fieldId or fieldId <= 0 then return fieldId or 0 end
    local farm = self:getFarmData(farmId or 1)
    if farm and farm.fieldClusterMembers and farm.fieldClusterMembers[fieldId] then
        local curr = farm.fieldClusterMembers[fieldId]
        local visited = { [fieldId] = true }
        while farm.fieldClusterMembers[curr] and farm.fieldClusterMembers[curr] ~= curr and not visited[curr] do
            visited[curr] = true
            curr = farm.fieldClusterMembers[curr]
        end
        return curr
    end
    return fieldId
end

---EN: Builds or returns cached farmland centers, bounding boxes, and geographic adjacency graph.
---UA: Будує або повертає кеш центрів, меж земельних ділянок та граф географічної суміжності.

function RHM_HarvestTracker:applyScannedFieldComponent(farmId, comp)
    if not g_currentMission or not g_currentMission:getIsServer() then return end
    if not comp or not comp.masterFieldId or comp.masterFieldId == 0 then return end

    local farm = self:getFarmData(farmId or 1)
    farm.scannedFields = farm.scannedFields or {}
    farm.fieldClusters = farm.fieldClusters or {}
    farm.fieldClusterMembers = farm.fieldClusterMembers or {}

    local masterId = comp.masterFieldId
    local membersCopy = {}
    local memberSet = {}
    for _, mId in ipairs(comp.memberFieldIds or {}) do
        if mId > 0 then
            table.insert(membersCopy, mId)
            memberSet[mId] = true
        end
    end

    -- Reconcile authoritative cluster membership for positive map field IDs
    -- Prefer any existing cluster master, active trip field, or field with saved harvest progress
    if #membersCopy > 1 and masterId > 0 then
        local targetMaster = nil
        for _, mId in ipairs(membersCopy) do
            if farm.fieldClusters[mId] ~= nil then
                targetMaster = mId
                break
            end
        end
        if targetMaster == nil and farm.currentTrip and (farm.currentTrip.fieldId or 0) > 0 and memberSet[farm.currentTrip.fieldId] then
            targetMaster = farm.currentTrip.fieldId
        end
        if targetMaster == nil and farm.combineTrips then
            for _, mTrip in pairs(farm.combineTrips) do
                if (mTrip.fieldId or 0) > 0 and memberSet[mTrip.fieldId] and ((mTrip.harvestedLiters or 0) > 0 or (mTrip.harvestedAreaHa or 0) > 0) then
                    targetMaster = mTrip.fieldId
                    break
                end
            end
        end
        if targetMaster == nil and farm.fieldStats then
            local bestLiters = 0
            for _, mId in ipairs(membersCopy) do
                local fs = farm.fieldStats[mId]
                if fs and (fs.harvestedLiters or 0) > bestLiters then
                    bestLiters = fs.harvestedLiters or 0
                    targetMaster = mId
                end
            end
        end
        targetMaster = targetMaster or membersCopy[1]
        masterId = targetMaster
        for _, mId in ipairs(membersCopy) do
            if mId ~= targetMaster then
                self:clusterFields(farmId, targetMaster, mId)
                if farm.currentTrip and farm.currentTrip.fieldId == mId then
                    farm.currentTrip.fieldId = targetMaster
                end
                if farm.combineTrips then
                    for _, mTrip in pairs(farm.combineTrips) do
                        if mTrip.fieldId == mId then
                            mTrip.fieldId = targetMaster
                        end
                    end
                end
            end
        end
        if farm.fieldClusters[targetMaster] then
            farm.fieldClusters[targetMaster].realAreaHa = comp.realAreaHa or 0
            -- Prune any previously false-merged members that BFS proved disconnected
            local toRemove = {}
            for oldMem, _ in pairs(farm.fieldClusters[targetMaster].members or {}) do
                if oldMem ~= targetMaster and not memberSet[oldMem] then
                    table.insert(toRemove, oldMem)
                end
            end
            for _, remId in ipairs(toRemove) do
                self:unclusterField(farmId, remId)
            end
        end
    elseif #membersCopy == 1 and masterId > 0 then
        local existingMaster = self:getMasterFieldId(farmId, masterId)
        if existingMaster ~= masterId then
            self:unclusterField(farmId, masterId)
        elseif farm.fieldClusters[masterId] then
            local toRemove = {}
            for oldMem, _ in pairs(farm.fieldClusters[masterId].members or {}) do
                if oldMem ~= masterId then
                    table.insert(toRemove, oldMem)
                end
            end
            for _, remId in ipairs(toRemove) do
                self:unclusterField(farmId, remId)
            end
        end
    end

    -- Evict stale scanned entries that belonged to any member of this component under another master
    for oldKey, oldEntry in pairs(farm.scannedFields) do
        if oldKey ~= masterId and oldEntry.memberFieldIds then
            for _, mId in ipairs(oldEntry.memberFieldIds) do
                if memberSet[mId] then
                    farm.scannedFields[oldKey] = nil
                    break
                end
            end
        end
    end

    local cropsCopy = {}
    for cKey, cInfo in pairs(comp.crops or {}) do
        cropsCopy[cKey] = {
            cropName = cInfo.cropName or cKey,
            title = cInfo.title or cInfo.cropName or cKey,
            totalAreaHa = cInfo.totalAreaHa or 0,
            remainingHa = cInfo.harvestableAreaHa or 0,
            cutAreaHa = cInfo.cutAreaHa or 0,
            stateKey = cInfo.stateKey or "growing"
        }
    end

    local env = g_currentMission and g_currentMission.environment
    farm.scannedFields[masterId] = {
        masterFieldId = masterId,
        memberFieldIds = membersCopy,
        realAreaHa = comp.realAreaHa or 0,
        baseXmlAreaHa = comp.baseXmlAreaHa or 0,
        isContract = comp.isContract == true,
        isCustom = comp.isCustom == true,
        customIndex = comp.customIndex or 0,
        lastScannedMs = comp.lastScannedMs or (g_time or 0),
        scannedYear = comp.scannedYear or (env and env.currentYear) or 1,
        scannedDay = comp.scannedDay or (env and env.currentDay) or 1,
        scannedPeriod = comp.scannedPeriod or (env and env.currentPeriod) or 1,
        crops = cropsCopy
    }

    local pending = self:getPendingFarmSync(farmId or 1)
    pending.fieldClusters = farm.fieldClusters
    pending.scannedFields = farm.scannedFields
    if farm.combineTrips then pending.combineTrips = farm.combineTrips end
    pending.currentTrip = farm.currentTrip
end

---EN: Returns the combined harvested area (ha) across all combines and saved field stats for a field/crop.
---    Prevents single-combine trip odometers from under-reporting % completion on multi-combine fields or after reload.
---UA: Повертає сумарну зібрану площу (га) по всіх комбайнах і збереженій статистиці поля для точного % прогресу.

function RHM_HarvestTracker:areFieldsPhysicallyConnected(farmId, fieldIdA, fieldIdB, ignoreCluster)
    if not fieldIdA or not fieldIdB or fieldIdA <= 0 or fieldIdB <= 0 or fieldIdA == fieldIdB then
        return false
    end

    local farm = self:getFarmData(farmId or 1)
    if not farm then return false end

    -- Fast-path when cluster membership is trusted
    if not ignoreCluster and farm.fieldClusterMembers and farm.fieldClusterMembers[fieldIdA] and farm.fieldClusterMembers[fieldIdB] then
        if farm.fieldClusterMembers[fieldIdA] == farm.fieldClusterMembers[fieldIdB] then
            return true
        end
    end

    -- Authoritative ground-truth check via RHM_FieldScanner connected-component BFS
    local scanner = g_realisticHarvestManager and g_realisticHarvestManager.fieldScanner
    if scanner ~= nil then
        local compA = (scanner.getServerComponentByFieldId and scanner:getServerComponentByFieldId(farmId, fieldIdA))
                   or (scanner.getClientComponentByFieldId and scanner:getClientComponentByFieldId(farmId, fieldIdA))
        local compB = (scanner.getServerComponentByFieldId and scanner:getServerComponentByFieldId(farmId, fieldIdB))
                   or (scanner.getClientComponentByFieldId and scanner:getClientComponentByFieldId(farmId, fieldIdB))
        if compA ~= nil and compB ~= nil then
            return compA.id == compB.id
        end
        if compA ~= nil and compB == nil then
            -- Full BFS starting from fieldIdA reached all physically bridged farmlands and did not touch fieldIdB
            return false
        end
        if compB ~= nil and compA == nil then
            return false
        end
    end

    -- Check previously synced scannedFields clusters
    if farm.scannedFields then
        for _, sf in pairs(farm.scannedFields) do
            if sf.memberFieldIds and #sf.memberFieldIds > 1 then
                local hasA, hasB = false, false
                for _, mId in ipairs(sf.memberFieldIds) do
                    if mId == fieldIdA then hasA = true end
                    if mId == fieldIdB then hasB = true end
                end
                if hasA and hasB then
                    return true
                elseif hasA or hasB then
                    return false
                end
            end
        end
    end

    return false
end

---EN: Discovers all connected/merged fields via transitive Breadth-First Search (BFS) graph traversal.
---UA: Проактивно виявляє всі зв'язані/об'єднані поля за допомогою транзитивного хвильового пошуку (BFS).
function RHM_HarvestTracker:discoverAndClusterMergedFields(farmId, startFieldId, combine)
    if not g_currentMission:getIsServer() then return end
    if not startFieldId or startFieldId <= 0 then return end
    local farm = self:getFarmData(farmId or 1)
    if not farm then return end

    local existingMaster = self:getMasterFieldId(farmId, startFieldId)
    local ownedIds = self:getOwnedFieldIds(farmId)
    ownedIds[startFieldId] = true

    -- Transitive BFS traversal across owned fields starting strictly from seed field
    local queue = { startFieldId }
    local visited = { [startFieldId] = true }
    local clusterGroup = { [startFieldId] = true }

    while #queue > 0 do
        local currentField = table.remove(queue, 1)
        for candId, _ in pairs(ownedIds) do
            if not visited[candId] then
                if self:areFieldsPhysicallyConnected(farmId, currentField, candId, true) then
                    visited[candId] = true
                    clusterGroup[candId] = true
                    table.insert(queue, candId)
                end
            end
        end
    end

    -- Re-verify existing cluster members: prune any invalid/separated fields
    if existingMaster and farm.fieldClusters and farm.fieldClusters[existingMaster] then
        for oldMId, _ in pairs(farm.fieldClusters[existingMaster].members or {}) do
            if oldMId == existingMaster or self:areFieldsPhysicallyConnected(farmId, existingMaster, oldMId, true) then
                clusterGroup[oldMId] = true
            else
                self:unclusterField(farmId, oldMId)
            end
        end
    end

    local count = 0
    local sortedMembers = {}
    for mId, _ in pairs(clusterGroup) do
        count = count + 1
        table.insert(sortedMembers, mId)
    end
    table.sort(sortedMembers)

    local masterId = existingMaster or startFieldId or sortedMembers[1]

    if count > 1 then
        for _, mId in ipairs(sortedMembers) do
            if mId ~= masterId then
                self:clusterFields(farmId, masterId, mId)
            end
        end

        local memberStr = table.concat(sortedMembers, ", ")
        rhm_log(string.format("[RHM_HarvestTracker] Transitive Field Cluster active: Master Field %d (Members: [%s])", masterId, memberStr))
    end
end

---EN: Clusters a member field under a master field, merging existing stats and clusters
---UA: Об'єднує підпорядковане поле з майстер-полем у єдиний кластер
function RHM_HarvestTracker:clusterFields(farmId, masterId, memberId)
    if not g_currentMission:getIsServer() then return end
    if not masterId or not memberId or masterId <= 0 or memberId <= 0 or masterId == memberId then return end
    local farm = self:getFarmData(farmId or 1)
    farm.fieldClusters = farm.fieldClusters or {}
    farm.fieldClusterMembers = farm.fieldClusterMembers or {}

    local targetMaster = farm.fieldClusterMembers[masterId] or masterId
    local memberExistingMaster = farm.fieldClusterMembers[memberId]

    farm.fieldClusters[targetMaster] = farm.fieldClusters[targetMaster] or { members = { [targetMaster] = true } }
    farm.fieldClusters[targetMaster].members[targetMaster] = true
    farm.fieldClusters[targetMaster].members[memberId] = true
    farm.fieldClusterMembers[memberId] = targetMaster

    if memberExistingMaster and memberExistingMaster ~= targetMaster and farm.fieldClusters[memberExistingMaster] then
        for childId, _ in pairs(farm.fieldClusters[memberExistingMaster].members) do
            farm.fieldClusters[targetMaster].members[childId] = true
            farm.fieldClusterMembers[childId] = targetMaster
        end
        farm.fieldClusters[memberExistingMaster] = nil
    end

    -- Merge member fieldStats into master fieldStats
    if farm.fieldStats and farm.fieldStats[memberId] then
        local mStat = farm.fieldStats[memberId]
        local tStat = farm.fieldStats[targetMaster]
        if not tStat then
            farm.fieldStats[targetMaster] = mStat
            tStat = mStat
            tStat.fieldId = targetMaster
        else
            tStat.harvestedLiters = (tStat.harvestedLiters or 0) + (mStat.harvestedLiters or 0)
            tStat.harvestedMassKg = (tStat.harvestedMassKg or 0) + (mStat.harvestedMassKg or 0)
            tStat.harvestedAreaHa = (tStat.harvestedAreaHa or 0) + (mStat.harvestedAreaHa or 0)
            tStat.sessionDuration = (tStat.sessionDuration or 0) + (mStat.sessionDuration or 0)
            if mStat._lastDurationTimeMs ~= nil then
                tStat._lastDurationTimeMs = math.max(tStat._lastDurationTimeMs or 0, mStat._lastDurationTimeMs)
            end
            tStat.lostLiters = (tStat.lostLiters or 0) + (mStat.lostLiters or 0)
            tStat.lossMoney = (tStat.lossMoney or 0) + (mStat.lossMoney or 0)
            tStat.fuelUsedL = (tStat.fuelUsedL or 0) + (mStat.fuelUsedL or 0)
            tStat.operationsCount = math.max(tStat.operationsCount or 0, mStat.operationsCount or 0)
            if mStat.reasons then
                tStat.reasons = tStat.reasons or { speed = 0, settings = 0, moisture = 0, wear = 0, slope = 0 }
                for rK, rV in pairs(mStat.reasons) do
                    tStat.reasons[rK] = (tStat.reasons[rK] or 0) + rV
                end
            end
            if mStat.cropVolumes then
                tStat.cropVolumes = tStat.cropVolumes or {}
                for cK, cV in pairs(mStat.cropVolumes) do
                    tStat.cropVolumes[cK] = (tStat.cropVolumes[cK] or 0) + cV
                end
            end
            if mStat.strawStats then
                tStat.strawStats = tStat.strawStats or {
                    harvestedLiters = 0, harvestedMassKg = 0, harvestedAreaHa = 0,
                    lostLiters = 0, lossMoney = 0, fuelUsedL = 0, sessionDuration = 0, operationsCount = 0
                }
                local ts = tStat.strawStats
                local ms = mStat.strawStats
                ts.harvestedLiters = (ts.harvestedLiters or 0) + (ms.harvestedLiters or 0)
                ts.harvestedMassKg = (ts.harvestedMassKg or 0) + (ms.harvestedMassKg or 0)
                ts.harvestedAreaHa = (ts.harvestedAreaHa or 0) + (ms.harvestedAreaHa or 0)
                ts.lostLiters = (ts.lostLiters or 0) + (ms.lostLiters or 0)
                ts.lossMoney = (ts.lossMoney or 0) + (ms.lossMoney or 0)
                ts.fuelUsedL = (ts.fuelUsedL or 0) + (ms.fuelUsedL or 0)
                ts.sessionDuration = (ts.sessionDuration or 0) + (ms.sessionDuration or 0)
                ts.operationsCount = math.max(ts.operationsCount or 0, ms.operationsCount or 0)
                if ms._lastDurationTimeMs ~= nil then
                    ts._lastDurationTimeMs = math.max(ts._lastDurationTimeMs or 0, ms._lastDurationTimeMs)
                end
            end
        end
        farm.fieldStats[memberId] = nil
    end

    local pending = self:getPendingFarmSync(farmId or 1)
    pending.fieldClusters = farm.fieldClusters
    pending.fieldStats = farm.fieldStats or {}
    pending.replaceFieldStats = true
end

---EN: Removes a member field from its cluster
---UA: Вилучає поле з кластера
function RHM_HarvestTracker:unclusterField(farmId, memberId)
    if not g_currentMission:getIsServer() then return end
    if not memberId or memberId <= 0 then return end
    local farm = self:getFarmData(farmId or 1)
    if not farm or not farm.fieldClusterMembers then return end
    local masterId = farm.fieldClusterMembers[memberId]
    if masterId and farm.fieldClusters and farm.fieldClusters[masterId] then
        farm.fieldClusters[masterId].members[memberId] = nil
        local hasOther = false
        for cId, _ in pairs(farm.fieldClusters[masterId].members) do
            if cId ~= masterId then hasOther = true break end
        end
        if not hasOther then
            farm.fieldClusters[masterId] = nil
        end
    end
    farm.fieldClusterMembers[memberId] = nil
    local pending = self:getPendingFarmSync(farmId or 1)
    pending.fieldClusters = farm.fieldClusters
    pending.fieldStats = farm.fieldStats or {}
    pending.replaceFieldStats = true
end

---EN: Returns sorted list of all member fields in a cluster
---UA: Повертає відсортований список усіх номерів полів у кластері
function RHM_HarvestTracker:getClusterMembers(farmId, masterId)
    local farm = self:getFarmData(farmId or 1)
    if not farm or not masterId or masterId <= 0 then return { masterId or 0 } end
    local trueMaster = (farm.fieldClusterMembers and farm.fieldClusterMembers[masterId]) or masterId
    if not farm.fieldClusters or not farm.fieldClusters[trueMaster] then
        return { masterId }
    end
    local list = {}
    for cId, _ in pairs(farm.fieldClusters[trueMaster].members) do
        table.insert(list, cId)
    end
    table.sort(list)
    return list
end

