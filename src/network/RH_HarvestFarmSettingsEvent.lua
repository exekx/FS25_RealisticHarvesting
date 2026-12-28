-- ============================================================================
-- RH_HarvestFarmSettingsEvent.lua
-- Realistic Harvesting Mod - Farm Harvesting Settings Sync Event
-- ============================================================================
-- Technical architecture:
--   Bi-directional:
--     Client -> Server: Sends requested farm settings change.
--     Server: Validates permissions, applies changes, persists to XML.
--     Server -> Clients: Broadcasts updated settings to all clients of this farm.
-- ============================================================================

RH_HarvestFarmSettingsEvent = {}
local HarvestFarmSettingsEvent_mt = Class(RH_HarvestFarmSettingsEvent, Event)

InitEventClass(RH_HarvestFarmSettingsEvent, "RH_HarvestFarmSettingsEvent")

function RH_HarvestFarmSettingsEvent.emptyNew()
    return Event.new(HarvestFarmSettingsEvent_mt)
end

function RH_HarvestFarmSettingsEvent.new(farmId, settings)
    local self = RH_HarvestFarmSettingsEvent.emptyNew()
    self.farmId = farmId or 1
    self.settings = settings or {}
    return self
end

function RH_HarvestFarmSettingsEvent:writeStream(streamId, connection)
    streamWriteUInt8(streamId, self.farmId)
    streamWriteBool(streamId, self.settings.aiSpeedLimiter ~= false)
    streamWriteFloat32(streamId, self.settings.aiMaxLossPct or 2.0)
    streamWriteBool(streamId, self.settings.volunteerCrops ~= false)
    streamWriteBool(streamId, self.settings.autoResetOnFieldChange ~= false)
    streamWriteUInt8(streamId, self.settings.autoResetMode or (self.settings.autoResetOnFieldChange ~= false and 1 or 3))
end

function RH_HarvestFarmSettingsEvent:readStream(streamId, connection)
    self.farmId = streamReadUInt8(streamId)
    self.settings = {
        aiSpeedLimiter = streamReadBool(streamId),
        aiMaxLossPct = streamReadFloat32(streamId),
        volunteerCrops = streamReadBool(streamId),
        autoResetOnFieldChange = streamReadBool(streamId),
        autoResetMode = streamReadUInt8(streamId)
    }
    self:run(connection)
end

function RH_HarvestFarmSettingsEvent:run(connection)
    local tracker = g_realisticHarvestManager and g_realisticHarvestManager.harvestTracker
    if not tracker then return end

    if g_currentMission:getIsServer() then
        local user, userId = nil, nil
        if connection and RH_SettingsSync and RH_SettingsSync.resolveUserByConnection then
            user, userId = RH_SettingsSync.resolveUserByConnection(connection)
        end
        if connection and not connection:getIsServer() and user == nil and userId == nil then return end
        local lossPct = tonumber(self.settings.aiMaxLossPct)
        if lossPct == nil or lossPct ~= lossPct then
            lossPct = 2.0
        end
        self.settings.aiMaxLossPct = math.max(0.5, math.min(10.0, lossPct))
        local arMode = math.floor((tonumber(self.settings.autoResetMode) or 1) + 0.5)
        self.settings.autoResetMode = math.max(1, math.min(3, arMode))
        local senderUser = user or (userId ~= nil and { userId = userId } or nil)
        tracker:updateFarmSettings(self.farmId, self.settings, senderUser)
    else
        if not connection or not connection:getIsServer() then return end
        local farm = tracker:getFarmData(self.farmId)
        if farm and farm.farmSettings then
            farm.farmSettings.aiSpeedLimiter = self.settings.aiSpeedLimiter
            farm.farmSettings.aiMaxLossPct = self.settings.aiMaxLossPct
            farm.farmSettings.volunteerCrops = self.settings.volunteerCrops
            farm.farmSettings.autoResetOnFieldChange = self.settings.autoResetOnFieldChange
            farm.farmSettings.autoResetMode = self.settings.autoResetMode or (self.settings.autoResetOnFieldChange and 1 or 3)
        end

        if g_realisticHarvestManager and g_realisticHarvestManager.harvestHistoryGUI and g_realisticHarvestManager.harvestHistoryGUI.isOpen then
            g_realisticHarvestManager.harvestHistoryGUI:refreshCurrentPage()
        end
    end
end
