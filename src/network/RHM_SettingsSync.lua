-- EN: Helper class for dispatching settings synchronization events over the network.
--     Provides methods to broadcast settings from server to all clients,
--     or to send an update from a client admin to the server.
-- UA: Допоміжний клас для відправлення подій синхронізації налаштувань по мережі.
--     Надає методи для трансляції налаштувань від сервера до всіх клієнтів,
--     або для надсилання оновлення від клієнта-адміністратора на сервер.
RHM_SettingsSync = {}

-- EN: Safely resolves the (user, userId, userManager) tuple for a client network connection on the server.
--     Supports FS25 UserManager API (getUserIdByConnection) with fallbacks across user storage layouts.
-- UA: Безпечно визначає (user, userId, userManager) для мережевого з'єднання клієнта на сервері.
function RHM_SettingsSync.resolveUserByConnection(connection)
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

-- EN: Returns true if the given client connection has server master/admin privileges.
-- UA: Повертає true, якщо мережеве з'єднання клієнта має права адміністратора сервера (master user).
function RHM_SettingsSync.isConnectionMasterUser(connection)
    local user, userId, userManager = RHM_SettingsSync.resolveUserByConnection(connection)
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

-- EN: Broadcasts server settings to all clients. If called from a client admin, sends to server first.
-- UA: Транслює серверні налаштування всім клієнтам. Якщо викликано від клієнта-адміна, спочатку надсилає на сервер.
function RHM_SettingsSync:sendToClients(settings, settingName)
    -- EN: Safety check for mission
    -- UA: Перевірка безпеки для місії
    if not g_currentMission then
        rhm_log("RHM [Network]: RHM: [Sync] Error - g_currentMission is nil")
        return
    end
    
    if not g_currentMission:getIsServer() then
        -- EN: We are a client (admin) — send the update to the server first.
        -- UA: Ми клієнт (адміністратор) — спочатку надсилаємо оновлення на сервер.
        self:sendToServer(settings, settingName)
        return
    end

    -- EN: We are the server — broadcast the event to all connected clients.
    -- UA: Ми сервер — транслюємо подію всім підключеним клієнтам.
    if not g_server then
        rhm_log("RHM [Network]: RHM: [Sync] Error - g_server is nil on server")
        return
    end
    
    local event = RHM_SettingsSyncEvent.new(settings, settingName)
    g_server:broadcastEvent(event)
end

-- EN: Sends a settings update from a client admin to the server.
--     Only works if the caller is a client (not the server itself).
-- UA: Надсилає оновлення налаштувань від клієнта-адміністратора на сервер.
--     Працює тільки якщо викликано на клієнті (не на самому сервері).
function RHM_SettingsSync:sendToServer(settings, settingName)
    if g_currentMission:getIsServer() then
        return
    end

    if g_client == nil then
        rhm_log("RHM [Network]: RHM: [Sync] Error - g_client is nil")
        return
    end

    local connection = g_client:getServerConnection()
    if connection == nil then
        rhm_log("RHM [Network]: RHM: [Sync] Error - Server connection is nil")
        return
    end

    rhm_log(string.format("RHM [Network]: RHM: [Sync] Sending event to server via connection %s", tostring(connection)))
    
    local event = RHM_SettingsSyncEvent.new(settings, settingName)
    connection:sendEvent(event)

    rhm_log(string.format("RHM [Network]: RHM: [Sync] Event sent (Motor: %d, Loss: %d)", tostring(settings.difficultyMotor or 2), tostring(settings.difficultyLoss or 2)))
end



