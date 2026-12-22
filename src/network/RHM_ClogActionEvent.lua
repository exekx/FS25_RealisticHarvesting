-- ============================================================================
-- RHM_ClogActionEvent.lua
-- Realistic Harvesting Mod - Multiplayer Network Event for Clogging Clear Actions
-- ============================================================================
-- Synchronizes feeder reverse clearing and on-foot manual blockage clearing
-- from client players to the authoritative server, including proximity validation.
-- ============================================================================

RHM_ClogActionEvent = {}
local RHM_ClogActionEvent_mt = Class(RHM_ClogActionEvent, Event)

InitEventClass(RHM_ClogActionEvent, "RHM_ClogActionEvent")

RHM_ClogActionEvent.ACTION_REVERSE_COMPLETE = 1
RHM_ClogActionEvent.ACTION_MANUAL_CLEAR_COMPLETE = 2
RHM_ClogActionEvent.ACTION_SET_REVERSING = 3

function RHM_ClogActionEvent.emptyNew()
    local self = Event.new(RHM_ClogActionEvent_mt)
    return self
end

---EN: Creates a clogging clearing action event for a target harvester.
---@param vehicle table Target combine/forage/root harvester
---@param actionType number One of RHM_ClogActionEvent.ACTION_*
---@param flagValue boolean|nil Optional boolean state (used for ACTION_SET_REVERSING)
function RHM_ClogActionEvent.new(vehicle, actionType, flagValue)
    local self = RHM_ClogActionEvent.emptyNew()
    self.vehicle = vehicle
    self.actionType = actionType or RHM_ClogActionEvent.ACTION_REVERSE_COMPLETE
    self.flagValue = flagValue == true
    return self
end

function RHM_ClogActionEvent:readStream(streamId, connection)
    self.vehicle = NetworkUtil.readNodeObject(streamId)
    self.actionType = streamReadUInt8(streamId)
    self.flagValue = streamReadBool(streamId)
    self:run(connection)
end

function RHM_ClogActionEvent:writeStream(streamId, connection)
    NetworkUtil.writeNodeObject(streamId, self.vehicle)
    streamWriteUInt8(streamId, self.actionType or RHM_ClogActionEvent.ACTION_REVERSE_COMPLETE)
    streamWriteBool(streamId, self.flagValue == true)
end

---EN: Validates server authority, farm access, and proximity before applying clog state changes.
function RHM_ClogActionEvent:run(connection)
    if g_server == nil or (connection ~= nil and connection:getIsServer()) then
        return
    end

    local vehicle = self.vehicle
    if vehicle == nil or (vehicle.getIsSynchronized ~= nil and not vehicle:getIsSynchronized())
        or vehicle.spec_rhm_Combine == nil or vehicle.spec_rhm_Combine.cloggingSystem == nil then
        return
    end

    local spec = vehicle.spec_rhm_Combine
    local clogSys = spec.cloggingSystem

    -- Fail-closed farm access verification for remote senders
    if connection ~= nil and not connection:getIsServer() then
        local user, userId = nil, nil
        if RHM_SettingsSync and RHM_SettingsSync.resolveUserByConnection then
            user, userId = RHM_SettingsSync.resolveUserByConnection(connection)
        elseif g_currentMission and g_currentMission.userManager and g_currentMission.userManager.getUserIdByConnection then
            userId = g_currentMission.userManager:getUserIdByConnection(connection)
        end
        if user == nil and userId == nil then
            return
        end
        local farm = (userId ~= nil and g_farmManager and g_farmManager.getFarmByUserId and g_farmManager:getFarmByUserId(userId))
            or (user and user.getUniqueUserId and g_farmManager and g_farmManager.getFarmForUniqueUserId and g_farmManager:getFarmForUniqueUserId(user:getUniqueUserId()))
        local spectatorId = FarmManager and FarmManager.SPECTATOR_FARM_ID
        if farm == nil or farm.farmId == nil or farm.farmId == 0 or (spectatorId ~= nil and farm.farmId == spectatorId) then
            return
        end
        local ah = g_currentMission and g_currentMission.accessHandler
        if ah and ah.canFarmAccess then
            if not ah:canFarmAccess(farm.farmId, vehicle) then
                return
            end
        else
            local vehicleFarmId = (vehicle.getOwnerFarmId and vehicle:getOwnerFarmId()) or AccessHandler.EVERYONE
            if vehicleFarmId ~= AccessHandler.EVERYONE and vehicleFarmId ~= 0 and farm.farmId ~= vehicleFarmId then
                if not (ah and ah.canFarmAccessOtherId and ah:canFarmAccessOtherId(farm.farmId, vehicleFarmId)) then
                    return
                end
            end
        end
    end

    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    if self.actionType == RHM_ClogActionEvent.ACTION_SET_REVERSING then
        clogSys:setPlayerReversing(vehicle, self.flagValue == true)
    elseif self.actionType == RHM_ClogActionEvent.ACTION_REVERSE_COMPLETE then
        -- Enforce realistic mode rule: hard blockage requires on-foot clearing when cloggingMode == 3
        local cloggingMode = (settings and settings.cloggingMode) or 2
        if clogSys.clogState == RHM_CloggingSystem.STATE_BLOCKED and cloggingMode == 3 then
            return
        end
        local speedKmh = (vehicle.getLastSpeed and vehicle:getLastSpeed()) or 0
        if speedKmh > 3.0 or (clogSys.clogState < RHM_CloggingSystem.STATE_SLIP_CLUTCH and (clogSys.clogLevel or 0) <= 5.0) then
            return
        end
        clogSys:clearBlockage(vehicle)
    elseif self.actionType == RHM_ClogActionEvent.ACTION_MANUAL_CLEAR_COMPLETE then
        if clogSys.clogState ~= RHM_CloggingSystem.STATE_BLOCKED and (clogSys.clogLevel or 0) < 65.0 then
            return
        end
        if connection ~= nil and not connection:getIsServer() and g_currentMission and g_currentMission.playerSystem and g_currentMission.playerSystem.getPlayerByConnection then
            local player = g_currentMission.playerSystem:getPlayerByConnection(connection)
            local pNode = player and player.rootNode
            local vNode = vehicle.rootNode
            if pNode ~= nil and pNode ~= 0 and vNode ~= nil and vNode ~= 0 and entityExists(pNode) and entityExists(vNode) then
                local px, py, pz = getWorldTranslation(pNode)
                local vx, vy, vz = getWorldTranslation(vNode)
                local distSq = (px - vx) ^ 2 + (py - vy) ^ 2 + (pz - vz) ^ 2
                if distSq > (16.0 * 16.0) then
                    return
                end
            end
        end
        clogSys:clearBlockage(vehicle)
    end

    rhm_Combine.syncCloggingData(vehicle, spec)
    if rhm_Combine and rhm_Combine.raiseDataDirty then
        rhm_Combine.raiseDataDirty(vehicle)
    end
end
