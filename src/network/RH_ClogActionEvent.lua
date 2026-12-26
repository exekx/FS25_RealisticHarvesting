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
    if not RH_NetworkAuth.canConnectionModifyVehicle(connection, vehicle) then
        return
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
            if pNode == nil or pNode == 0 or vNode == nil or vNode == 0 or not entityExists(pNode) or not entityExists(vNode) then
                return
            end
            local px, py, pz = getWorldTranslation(pNode)
            local vx, vy, vz = getWorldTranslation(vNode)
            local distSq = (px - vx) ^ 2 + (py - vy) ^ 2 + (pz - vz) ^ 2
            if distSq > (16.0 * 16.0) then
                return
            end
        end
        clogSys:clearBlockage(vehicle)
    end

    rhm_Combine.syncCloggingData(vehicle, spec)
    if rhm_Combine and rhm_Combine.raiseDataDirty then
        rhm_Combine.raiseDataDirty(vehicle)
    end
end
