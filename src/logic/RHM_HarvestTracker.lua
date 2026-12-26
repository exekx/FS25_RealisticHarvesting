-- ============================================================================
-- RHM_HarvestTracker.lua
-- Realistic Harvesting Mod - Server-Authoritative Field Trip & Fleet Tracker
-- ============================================================================
-- Technical architecture:
--   Tracks active field trip odometers, fleet statistics, multi-season history,
--   and farm-specific harvesting configuration.
--   Strictly server-authoritative in multiplayer/dedicated server environments.
--   Data is isolated by farmId and persisted to realisticHarvestingData.xml.
-- ============================================================================

RHM_HarvestTracker = {}
local HarvestTracker_mt = Class(RHM_HarvestTracker)

RHM_HarvestTracker.RANK_A = "A"
RHM_HarvestTracker.RANK_B = "B"
RHM_HarvestTracker.RANK_C = "C"
RHM_HarvestTracker.RANK_D = "D"

RHM_HarvestTracker.THRESHOLD_RANK_A = 1.5
RHM_HarvestTracker.THRESHOLD_RANK_B = 3.0
RHM_HarvestTracker.THRESHOLD_RANK_C = 4.5

function RHM_HarvestTracker.new()
    local self = setmetatable({}, HarvestTracker_mt)
    self.farms = {}
    self.timeSinceLastSync = 0
    self.syncInterval = 1000 -- 1 second interval for delta broadcast
    self.isDirty = false
    self.dataVersion = 1
    return self
end

function RHM_HarvestTracker:markDataDirty()
    self.dataVersion = (self.dataVersion or 0) + 1
end

-- Only changed menu records enter the periodic network payload.
function RHM_HarvestTracker:getPendingFarmSync(farmId)
    self.pendingFarmSync = self.pendingFarmSync or {}
    local pending = self.pendingFarmSync[farmId]
    if not pending then
        pending = { combineTrips = {}, fieldStats = {}, fleetStats = {}, yearlyStats = {} }
        self.pendingFarmSync[farmId] = pending
    end
    self.isDirty = true
    self.dataVersion = (self.dataVersion or 0) + 1
    return pending
end


function RHM_HarvestTracker:update(dt)
    if not g_currentMission:getIsServer() then return end

    if self.needsFleetPrune then
        self.needsFleetPrune = false
        for farmId in pairs(self.farms) do self:pruneMissionFleetStats(farmId) end
    end
    self.timeSinceLastSync = self.timeSinceLastSync + dt
    if self.timeSinceLastSync >= self.syncInterval then
        if self.isDirty then
            self:broadcastUpdates()
            self.isDirty = false
        end
        self.timeSinceLastSync = 0
    end
end

---Archives the current active trip into season history and clears trip metrics

function RHM_HarvestTracker:broadcastUpdates()
    if not g_server then return end
    for farmId, pending in pairs(self.pendingFarmSync or {}) do
        g_server:broadcastEvent(RHM_HarvestUpdateStatsEvent.new(farmId, pending), nil, nil, nil)
    end
    self.pendingFarmSync = {}
end

-- ============================================================================
-- PERSISTENCE: Save & Load XML
-- ============================================================================

