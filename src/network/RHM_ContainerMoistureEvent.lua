-- ============================================================================
-- RHM_ContainerMoistureEvent.lua
-- Realistic Harvesting Mod - Trailer / Container Moisture Sync Event (FS25)
-- ============================================================================
-- EN: Server-to-client synchronization event replicating weighted moisture records
--     for trailers and transport containers (by vehicle uniqueId).
-- UA: Сервер->клієнт подія синхронізації зваженої вологості зерна в причепах
--     та контейнерах (за uniqueId техніки).
-- ============================================================================

RHM_ContainerMoistureEvent = {}
local RHM_ContainerMoistureEvent_mt = Class(RHM_ContainerMoistureEvent, Event)

InitEventClass(RHM_ContainerMoistureEvent, "RHM_ContainerMoistureEvent")

function RHM_ContainerMoistureEvent.emptyNew()
    return Event.new(RHM_ContainerMoistureEvent_mt)
end

---Creates a single or batch container moisture synchronization event.
---@param entriesOrUid table|string Either an array of `{ uid, moisture, fillType }` entries or a single uniqueId string
---@param moisturePct number|nil Moisture % (`<= 0` clears the entry) when passing a single uniqueId
---@param fillTypeIdx number|nil Optional FillType index when passing a single uniqueId
function RHM_ContainerMoistureEvent.new(entriesOrUid, moisturePct, fillTypeIdx)
    local self = RHM_ContainerMoistureEvent.emptyNew()
    self.entries = {}
    if type(entriesOrUid) == "table" then
        for _, e in ipairs(entriesOrUid) do
            if type(e) == "table" and type(e.uid) == "string" and e.uid ~= "" then
                table.insert(self.entries, {
                    uid = e.uid,
                    moisture = tonumber(e.moisture) or 0.0,
                    fillType = tonumber(e.fillType) or 0
                })
            end
        end
    elseif type(entriesOrUid) == "string" and entriesOrUid ~= "" then
        table.insert(self.entries, {
            uid = entriesOrUid,
            moisture = tonumber(moisturePct) or 0.0,
            fillType = tonumber(fillTypeIdx) or 0
        })
    end
    return self
end

function RHM_ContainerMoistureEvent:writeStream(streamId, connection)
    local count = (self.entries ~= nil) and math.min(65535, #self.entries) or 0
    streamWriteUInt16(streamId, count)
    for i = 1, count do
        local e = self.entries[i]
        streamWriteString(streamId, e.uid or "")
        streamWriteFloat32(streamId, e.moisture or 0.0)
        streamWriteUInt16(streamId, math.max(0, math.floor(e.fillType or 0)))
    end
end

function RHM_ContainerMoistureEvent:readStream(streamId, connection)
    local count = streamReadUInt16(streamId) or 0
    self.entries = {}
    for _ = 1, count do
        local uid = streamReadString(streamId)
        local moisture = streamReadFloat32(streamId)
        local fillType = streamReadUInt16(streamId)
        if uid ~= nil and uid ~= "" then
            table.insert(self.entries, {
                uid = uid,
                moisture = moisture,
                fillType = fillType
            })
        end
    end
    self:run(connection)
end

function RHM_ContainerMoistureEvent:run(connection)
    -- Accept container moisture updates strictly from the server
    if connection ~= nil and not connection:getIsServer() then
        return
    end
    local manager = g_realisticHarvestManager
    local ms = manager and manager.moistureSystem
    if ms ~= nil and ms.applySyncedContainerMoisture ~= nil and self.entries ~= nil then
        for _, e in ipairs(self.entries) do
            ms:applySyncedContainerMoisture(e.uid, e.moisture, e.fillType)
        end
    end
end
