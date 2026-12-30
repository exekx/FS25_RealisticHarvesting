-- EN: Shared vehicle lookup helpers for multiplayer replication and savegame relinking.
-- UA: Спільні функції пошуку техніки для мережевої реплікації та зв'язування сейвів.

RH_VehicleUtil = {}

function RH_VehicleUtil.getNetObjId(vehicle)
    if vehicle ~= nil and NetworkUtil ~= nil and NetworkUtil.getObjectId ~= nil then
        local nid = NetworkUtil.getObjectId(vehicle)
        if nid ~= nil and nid > 0 then
            return nid
        end
    end
    return nil
end

function RH_VehicleUtil.findVehicleByUniqueId(uniqueId)
    if type(uniqueId) ~= "string" or uniqueId == "" then
        return nil
    end
    local vehicles = (g_currentMission and g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles)
        or (g_currentMission and g_currentMission.vehicles)
    if vehicles == nil then
        return nil
    end
    for _, v in ipairs(vehicles) do
        if v ~= nil and v.uniqueId == uniqueId then
            return v
        end
    end
    return nil
end
