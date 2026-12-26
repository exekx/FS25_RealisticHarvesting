-- ============================================================================
-- RHM_ElevatorReceiptEvent.lua
-- Realistic Harvesting Mod - Elevator Grading Receipt Notification Event (FS25)
-- ============================================================================
-- EN: Lightweight server-to-client event delivering a debounced crop grading
--     receipt notification to clients belonging to the selling farm.
-- UA: Легка сервер->клієнт подія для показу підсумкової квитанції елеватора
--     з класом якості партії клієнтам відповідної ферми.
-- ============================================================================

RHM_ElevatorReceiptEvent = {}
local RHM_ElevatorReceiptEvent_mt = Class(RHM_ElevatorReceiptEvent, Event)

InitEventClass(RHM_ElevatorReceiptEvent, "RHM_ElevatorReceiptEvent")

function RHM_ElevatorReceiptEvent.emptyNew()
    return Event.new(RHM_ElevatorReceiptEvent_mt)
end

function RHM_ElevatorReceiptEvent.new(farmId, fillTypeIdx, grade, priceMod, deltaMoney, impurityPct, crackedPct, mTypeCode, ignoredMoisture)
    local self = RHM_ElevatorReceiptEvent.emptyNew()
    self.farmId = math.max(0, math.min(255, math.floor(tonumber(farmId) or 0)))
    self.fillTypeIdx = math.max(0, math.floor(tonumber(fillTypeIdx) or 0))
    self.grade = math.max(1, math.min(4, math.floor(tonumber(grade) or 2)))
    self.priceMod = tonumber(priceMod) or 0.0
    self.deltaMoney = tonumber(deltaMoney) or 0.0
    self.impurityPct = tonumber(impurityPct) or 0.0
    self.crackedPct = tonumber(crackedPct) or 0.0
    self.mTypeCode = math.max(1, math.min(3, math.floor(tonumber(mTypeCode) or 1)))
    self.ignoredMoisture = (ignoredMoisture == true)
    return self
end

function RHM_ElevatorReceiptEvent:writeStream(streamId, connection)
    streamWriteUInt8(streamId, self.farmId or 0)
    streamWriteUInt16(streamId, self.fillTypeIdx or 0)
    streamWriteUInt8(streamId, self.grade or 2)
    streamWriteFloat32(streamId, self.priceMod or 0.0)
    streamWriteFloat32(streamId, self.deltaMoney or 0.0)
    streamWriteFloat32(streamId, self.impurityPct or 0.0)
    streamWriteFloat32(streamId, self.crackedPct or 0.0)
    streamWriteUInt8(streamId, self.mTypeCode or 1)
    streamWriteBool(streamId, self.ignoredMoisture == true)
end

function RHM_ElevatorReceiptEvent:readStream(streamId, connection)
    self.farmId = streamReadUInt8(streamId)
    self.fillTypeIdx = streamReadUInt16(streamId)
    self.grade = streamReadUInt8(streamId)
    self.priceMod = streamReadFloat32(streamId)
    self.deltaMoney = streamReadFloat32(streamId)
    self.impurityPct = streamReadFloat32(streamId)
    self.crackedPct = streamReadFloat32(streamId)
    self.mTypeCode = streamReadUInt8(streamId)
    self.ignoredMoisture = streamReadBool(streamId)
    self:run(connection)
end

function RHM_ElevatorReceiptEvent:run(connection)
    -- Accept elevator grading receipts strictly from the server
    if connection ~= nil and not connection:getIsServer() then
        return
    end
    local localFarmId = 0
    if g_currentMission ~= nil and g_currentMission.getFarmId ~= nil then
        localFarmId = g_currentMission:getFarmId() or 0
    end
    if localFarmId <= 0 or localFarmId ~= self.farmId then
        return
    end
    local manager = g_realisticHarvestManager
    local qm = manager and manager.grainQualityManager
    if qm ~= nil and qm.showElevatorReceiptToast ~= nil then
        qm:showElevatorReceiptToast(
            self.fillTypeIdx,
            self.grade,
            self.priceMod,
            self.deltaMoney,
            self.impurityPct,
            self.crackedPct,
            self.mTypeCode,
            self.ignoredMoisture
        )
    end
end
