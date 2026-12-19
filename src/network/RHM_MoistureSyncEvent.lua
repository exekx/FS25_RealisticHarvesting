-- ============================================================================
-- RHM_MoistureSyncEvent.lua
-- Realistic Harvesting Mod - Multiplayer 3-Layer Moisture Sync Event (FS25)
-- ============================================================================
-- EN: Lightweight server-to-client synchronization event replicating the three
--     authoritative weather moisture layers (strawWetness, cropRainRetention,
--     soilWetness) to all connected clients.
-- UA: Легка подія сервер->клієнт для синхронізації трьох серверних шарів
--     вологості (солома/роса, зерно, ґрунт) на всіх підключених клієнтах.
-- ============================================================================

RHM_MoistureSyncEvent = {}
local RHM_MoistureSyncEvent_mt = Class(RHM_MoistureSyncEvent, Event)

InitEventClass(RHM_MoistureSyncEvent, "RHM_MoistureSyncEvent")

function RHM_MoistureSyncEvent.emptyNew()
    return Event.new(RHM_MoistureSyncEvent_mt)
end

function RHM_MoistureSyncEvent.new(strawWetness, cropRainRetention, soilWetness, strawDelta, grainDelta, soilDelta, drynessIndex, soilFrost)
    local self = RHM_MoistureSyncEvent.emptyNew()
    self.strawWetness = strawWetness or 0.0
    self.cropRainRetention = cropRainRetention or 0.0
    self.soilWetness = soilWetness or 0.24
    self.strawDelta = strawDelta or 0.0
    self.grainDelta = grainDelta or 0.0
    self.soilDelta = soilDelta or 0.0
    self.drynessIndex = drynessIndex or 0.0
    self.soilFrost = soilFrost or 0.0
    return self
end

function RHM_MoistureSyncEvent:writeStream(streamId, connection)
    streamWriteFloat32(streamId, self.strawWetness or 0.0)
    streamWriteFloat32(streamId, self.cropRainRetention or 0.0)
    streamWriteFloat32(streamId, self.soilWetness or 0.24)
    streamWriteFloat32(streamId, self.strawDelta or 0.0)
    streamWriteFloat32(streamId, self.grainDelta or 0.0)
    streamWriteFloat32(streamId, self.soilDelta or 0.0)
    streamWriteFloat32(streamId, self.drynessIndex or 0.0)
    streamWriteFloat32(streamId, self.soilFrost or 0.0)
end

function RHM_MoistureSyncEvent:readStream(streamId, connection)
    self.strawWetness = streamReadFloat32(streamId)
    self.cropRainRetention = streamReadFloat32(streamId)
    self.soilWetness = streamReadFloat32(streamId)
    self.strawDelta = streamReadFloat32(streamId)
    self.grainDelta = streamReadFloat32(streamId)
    self.soilDelta = streamReadFloat32(streamId)
    self.drynessIndex = streamReadFloat32(streamId)
    self.soilFrost = streamReadFloat32(streamId)
    self:run(connection)
end

function RHM_MoistureSyncEvent:run(connection)
    -- Only accept state updates coming from the server
    if connection ~= nil and not connection:getIsServer() then
        return
    end
    local manager = g_realisticHarvestManager
    if manager and manager.moistureSystem and manager.moistureSystem.applySyncedState then
        manager.moistureSystem:applySyncedState(
            self.strawWetness, self.cropRainRetention, self.soilWetness,
            self.strawDelta, self.grainDelta, self.soilDelta,
            self.drynessIndex, self.soilFrost
        )
    end
end
