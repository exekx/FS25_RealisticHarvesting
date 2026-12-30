-- EN: Centralized multiplayer connection authorization and farm-access verification.
--     Enforces fail-closed checks on spectators (farmId <= 0 / SPECTATOR_FARM_ID) and admin actions.
-- UA: Централізована авторизація мережевих з'єднань та перевірка доступу до ферми/техніки.
--     Виконує fail-closed блокування спостерігачів та неавторизованих команд.

RH_NetworkAuth = {}

function RH_NetworkAuth.resolveUserByConnection(connection)
    if connection == nil or g_currentMission == nil then
        return nil, nil, nil
    end
    local userManager = g_currentMission.userManager
    if userManager == nil then
        return nil, nil, nil
    end

    local user = nil
    local userId = nil

    if userManager.getUserByConnection ~= nil then
        user = userManager:getUserByConnection(connection)
    end
    if user == nil and userManager.getUserIdByConnection ~= nil then
        userId = userManager:getUserIdByConnection(connection)
    end

    if user == nil and userId ~= nil then
        if userManager.getUserByUserId ~= nil then
            user = userManager:getUserByUserId(userId)
        end
        if user == nil and userManager.idToUser ~= nil then
            user = userManager.idToUser[userId]
        end
        if user == nil and userManager.users ~= nil then
            local direct = userManager.users[userId]
            if direct ~= nil then
                user = direct
            else
                for _, u in pairs(userManager.users) do
                    local uid = (u.getId and u:getId()) or u.id or u.userId
                    if uid == userId then
                        user = u
                        break
                    end
                end
            end
        end
    end

    if userId == nil and user ~= nil then
        userId = (user.getId and user:getId()) or user.id or user.userId
    end

    return user, userId, userManager
end

function RH_NetworkAuth.isConnectionMasterUser(connection)
    local user, userId, userManager = RH_NetworkAuth.resolveUserByConnection(connection)
    if user ~= nil then
        if (user.getIsMasterUser ~= nil and user:getIsMasterUser()) or user.isMasterUser == true then
            return true
        end
    end
    if userId ~= nil and userManager ~= nil then
        if userManager.getIsUserMasterUser ~= nil and userManager:getIsUserMasterUser(userId) then
            return true
        end
        if userManager.masterUsers ~= nil and userManager.masterUsers[userId] then
            return true
        end
    end
    if userId ~= nil and g_currentMission ~= nil and g_currentMission.getIsUserMasterUser ~= nil
        and g_currentMission:getIsUserMasterUser(userId) then
        return true
    end
    return false
end

---EN: Fail-closed server-side check confirming a remote connection may control the target vehicle.
function RH_NetworkAuth.canConnectionModifyVehicle(connection, vehicle)
    if connection == nil or connection:getIsServer() then
        return true
    end
    if vehicle == nil then
        return false
    end

    local user, userId = RH_NetworkAuth.resolveUserByConnection(connection)
    if user == nil and userId == nil then
        return false
    end

    local fm = g_farmManager
    local farm = (userId ~= nil and fm and fm.getFarmByUserId and fm:getFarmByUserId(userId))
        or (user and user.getUniqueUserId and fm and fm.getFarmForUniqueUserId
            and fm:getFarmForUniqueUserId(user:getUniqueUserId()))
    local spectatorId = FarmManager and FarmManager.SPECTATOR_FARM_ID
    if farm == nil or farm.farmId == nil or farm.farmId <= 0
        or (spectatorId ~= nil and farm.farmId == spectatorId) then
        return false
    end

    local ah = g_currentMission and g_currentMission.accessHandler
    if ah and ah.canFarmAccess then
        return ah:canFarmAccess(farm.farmId, vehicle) == true
    end
    local vehicleFarmId = (vehicle.getOwnerFarmId and vehicle:getOwnerFarmId()) or AccessHandler.EVERYONE
    if vehicleFarmId == AccessHandler.EVERYONE or vehicleFarmId == 0 or farm.farmId == vehicleFarmId then
        return true
    end
    if ah and ah.canFarmAccessOtherId then
        return ah:canFarmAccessOtherId(farm.farmId, vehicleFarmId) == true
    end
    return false
end
