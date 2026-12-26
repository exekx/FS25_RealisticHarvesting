-- ============================================================================
-- RHM_ContainerMoistureEvent.lua
-- Realistic Harvesting Mod - Trailer / Container Moisture Sync Event (FS25)
-- ============================================================================
-- EN: Server-to-client synchronization event replicating weighted moisture records
--     for trailers and transport containers keyed by native network object ID.
-- UA: Сервер->клієнт подія синхронізації зваженої вологості зерна в причепах
--     та контейнерах (за нативним мережевим ID двигуна).
-- ============================================================================

RHM_ContainerMoistureEvent = {}
local RHM_ContainerMoistureEvent_mt = Class(RHM_ContainerMoistureEvent, Event)

InitEventClass(RHM_ContainerMoistureEvent, "RHM_ContainerMoistureEvent")

function RHM_ContainerMoistureEvent.emptyNew()
    return Event.new(RHM_ContainerMoistureEvent_mt)
end

---Creates a single or batch container moisture synchronization event.
---@param entriesOrNetObjId table|number Either an array of `{ netObjId, moisture, fillType }` entries or a single netObjId
---@param moisturePct number|nil Moisture % (`<= 0` clears the entry) when passing a single netObjId
---@param fillTypeIdx number|nil Optional FillType index when passing a single netObjId
function RHM_ContainerMoistureEvent.new(entriesOrNetObjId, moisturePct, fillTypeIdx)
    local self = RHM_ContainerMoistureEvent.emptyNew()
    self.entries = {}
    if type(entriesOrNetObjId) == "table" then
        for _, e in ipairs(entriesOrNetObjId) do
            local nid = (type(e) == "table") and tonumber(e.netObjId) or nil
            if nid ~= nil and nid > 0 then
                table.insert(self.entries, {
                    netObjId = nid,
                    moisture = tonumber(e.moisture) or 0.0,
                    fillType = tonumber(e.fillType) or 0
                })
            end
        end
    else
        local nid = tonumber(entriesOrNetObjId)
        if nid ~= nil and nid > 0 then
            table.insert(self.entries, {
                netObjId = nid,
                moisture = tonumber(moisturePct) or 0.0,
                fillType = tonumber(fillTypeIdx) or 0
            })
        end
    end
    return self
end

function RHM_ContainerMoistureEvent:writeStream(streamId, connection)
    local count = (self.entries ~= nil) and math.min(65535, #self.entries) or 0
    streamWriteUInt16(streamId, count)
    for i = 1, count do
        local e = self.entries[i]
        NetworkUtil.writeNodeObjectId(streamId, e.netObjId)
        streamWriteFloat32(streamId, e.moisture or 0.0)
        streamWriteUInt16(streamId, math.max(0, math.floor(e.fillType or 0)))
    end
end

function RHM_ContainerMoistureEvent:readStream(streamId, connection)
    local count = streamReadUInt16(streamId) or 0
    self.entries = {}
    for _ = 1, count do
        local netObjId = NetworkUtil.readNodeObjectId(streamId)
        local moisture = streamReadFloat32(streamId)
        local fillType = streamReadUInt16(streamId)
        if netObjId ~= nil and netObjId > 0 then
            table.insert(self.entries, {
                netObjId = netObjId,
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
    if ms ~= nil and ms.applySyncedContainerMoistureByNetId ~= nil and self.entries ~= nil then
        for _, e in ipairs(self.entries) do
            ms:applySyncedContainerMoistureByNetId(e.netObjId, e.moisture, e.fillType)
        end
    end
end
