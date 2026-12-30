-- ============================================================================
-- RH_HarvestUpdateStatsEvent.lua
-- Realistic Harvesting Mod - Lightweight Periodic Field Trip Delta Event
-- ============================================================================
-- Technical architecture:
--   Broadcasts live currentTrip metrics from Server to Clients for a specific farm.
--   Runs Server -> Client at ~1Hz interval when active.
-- ============================================================================

RH_HarvestUpdateStatsEvent = {}
local HarvestUpdateStatsEvent_mt = Class(RH_HarvestUpdateStatsEvent, Event)

InitEventClass(RH_HarvestUpdateStatsEvent, "RH_HarvestUpdateStatsEvent")

function RH_HarvestUpdateStatsEvent.emptyNew()
    return Event.new(HarvestUpdateStatsEvent_mt)
end

function RH_HarvestUpdateStatsEvent.new(farmId, farmData)
    local self = RH_HarvestUpdateStatsEvent.emptyNew()
    self.farmId = farmId or 1
    self.farmData = farmData
    self.isDelta = true
    return self
end

-- Initial snapshots and targeted deltas use the same field names and stream order.
function RH_HarvestUpdateStatsEvent:writeStream(streamId, connection)
    RH_HarvestSyncInitialEvent.writeStream(self, streamId, connection)
end

function RH_HarvestUpdateStatsEvent:readStream(streamId, connection)
    RH_HarvestSyncInitialEvent.readStream(self, streamId, connection)
end

function RH_HarvestUpdateStatsEvent:run(connection)
    RH_HarvestSyncInitialEvent.run(self, connection)
end
