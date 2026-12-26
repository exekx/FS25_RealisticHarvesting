-- ============================================================================
-- RHM_ContainerQualityEvent.lua
-- Realistic Harvesting Mod - Trailer / Container Quality Sync Event (FS25)
-- ============================================================================
-- EN: Server-to-client synchronization event replicating volume-weighted crop
--     quality and moisture batches for trailers and silo storages keyed by
--     native GIANTS Engine 10 network object ID (NetworkUtil.getObjectId).
-- UA: Сервер->клієнт подія синхронізації зваженої якості та вологості врожаю
--     в причепах і силосних сховищах (за нативним мережевим ID двигуна).
-- ============================================================================

RHM_ContainerQualityEvent = {}
local RHM_ContainerQualityEvent_mt = Class(RHM_ContainerQualityEvent, Event)

InitEventClass(RHM_ContainerQualityEvent, "RHM_ContainerQualityEvent")

function RHM_ContainerQualityEvent.emptyNew()
    return Event.new(RHM_ContainerQualityEvent_mt)
end

---Creates a single or batch container/storage quality synchronization event.
---For storage/silo entries, pass fuIdx=0 and netObjId=NetworkUtil.getObjectId(storage)
---(fillType=0 clears entire storage; moisture<-0.5 clears single fillType).
---@param entriesOrNetObjId table|number Either an array of batch entries or a single network object ID
---@param fuIdx number|nil FillUnit index (1..255 for vehicle, 0 for storage/silo)
---@param fillType number|nil FillType index (`0` clears entry)
---@param moisture number|nil Weighted moisture (%)
---@param impurity number|nil Weighted impurity / dirt tare / leaves (%)
---@param cracked number|nil Weighted cracked / bruised (%)
---@param mTypeCode number|nil 1=grain, 2=root, 3=specialty
function RHM_ContainerQualityEvent.new(entriesOrNetObjId, fuIdx, fillType, moisture, impurity, cracked, mTypeCode)
    local self = RHM_ContainerQualityEvent.emptyNew()
    self.entries = {}
    if type(entriesOrNetObjId) == "table" then
        for _, e in ipairs(entriesOrNetObjId) do
            local nid = (type(e) == "table") and tonumber(e.netObjId) or nil
            if nid ~= nil and nid > 0 then
                table.insert(self.entries, {
                    netObjId = nid,
                    fuIdx = math.max(0, math.min(255, math.floor(tonumber(e.fuIdx) or 0))),
                    fillType = math.max(0, math.floor(tonumber(e.fillType) or 0)),
                    moisture = tonumber(e.moisture) or 0.0,
                    impurity = tonumber(e.impurity) or 0.0,
                    cracked = tonumber(e.cracked) or 0.0,
                    mTypeCode = math.max(1, math.min(3, math.floor(tonumber(e.mTypeCode) or 1)))
                })
            end
        end
    else
        local nid = tonumber(entriesOrNetObjId)
        if nid ~= nil and nid > 0 then
            table.insert(self.entries, {
                netObjId = nid,
                fuIdx = math.max(0, math.min(255, math.floor(tonumber(fuIdx) or 0))),
                fillType = math.max(0, math.floor(tonumber(fillType) or 0)),
                moisture = tonumber(moisture) or 0.0,
                impurity = tonumber(impurity) or 0.0,
                cracked = tonumber(cracked) or 0.0,
                mTypeCode = math.max(1, math.min(3, math.floor(tonumber(mTypeCode) or 1)))
            })
        end
    end
    return self
end

function RHM_ContainerQualityEvent:writeStream(streamId, connection)
    local count = (self.entries ~= nil) and math.min(65535, #self.entries) or 0
    streamWriteUInt16(streamId, count)
    for i = 1, count do
        local e = self.entries[i]
        NetworkUtil.writeNodeObjectId(streamId, e.netObjId)
        streamWriteUInt8(streamId, math.max(0, math.min(255, math.floor(e.fuIdx or 0))))
        streamWriteUInt16(streamId, math.max(0, math.floor(e.fillType or 0)))
        streamWriteFloat32(streamId, e.moisture or 0.0)
        streamWriteFloat32(streamId, e.impurity or 0.0)
        streamWriteFloat32(streamId, e.cracked or 0.0)
        streamWriteUInt8(streamId, math.max(1, math.min(3, math.floor(e.mTypeCode or 1))))
    end
end

function RHM_ContainerQualityEvent:readStream(streamId, connection)
    local count = streamReadUInt16(streamId) or 0
    self.entries = {}
    for _ = 1, count do
        local netObjId = NetworkUtil.readNodeObjectId(streamId)
        local fuIdx = streamReadUInt8(streamId)
        local fillType = streamReadUInt16(streamId)
        local moisture = streamReadFloat32(streamId)
        local impurity = streamReadFloat32(streamId)
        local cracked = streamReadFloat32(streamId)
        local mTypeCode = streamReadUInt8(streamId)
        if netObjId ~= nil and netObjId > 0 then
            table.insert(self.entries, {
                netObjId = netObjId,
                fuIdx = fuIdx,
                fillType = fillType,
                moisture = moisture,
                impurity = impurity,
                cracked = cracked,
                mTypeCode = mTypeCode
            })
        end
    end
    self:run(connection)
end

function RHM_ContainerQualityEvent:run(connection)
    -- Accept container quality updates strictly from the server
    if connection ~= nil and not connection:getIsServer() then
        return
    end
    local manager = g_realisticHarvestManager
    local qm = manager and manager.grainQualityManager
    if qm ~= nil and self.entries ~= nil then
        for _, e in ipairs(self.entries) do
            if (e.netObjId or 0) > 0 then
                if (e.fuIdx or 0) == 0 then
                    if (e.fillType or 0) <= 0 then
                        if qm.applySyncedStorageClearByNetId ~= nil then
                            qm:applySyncedStorageClearByNetId(e.netObjId)
                        end
                    elseif (e.moisture or 0.0) < -0.5 then
                        if qm.applySyncedStorageBatchByNetId ~= nil then
                            qm:applySyncedStorageBatchByNetId(e.netObjId, e.fillType, nil)
                        end
                    else
                        if qm.applySyncedStorageBatchByNetId ~= nil then
                            qm:applySyncedStorageBatchByNetId(
                                e.netObjId, e.fillType, e.moisture, e.impurity, e.cracked, e.mTypeCode
                            )
                        end
                    end
                elseif qm.applySyncedVehicleBatchByNetId ~= nil then
                    qm:applySyncedVehicleBatchByNetId(
                        e.netObjId, e.fuIdx, e.fillType, e.moisture, e.impurity, e.cracked, e.mTypeCode
                    )
                end
            end
        end
    end
end
