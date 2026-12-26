-- EN: Helper class for dispatching settings synchronization events over the network.
--     Provides methods to broadcast settings from server to all clients,
--     or to send an update from a client admin to the server.
-- UA: Допоміжний клас для відправлення подій синхронізації налаштувань по мережі.
--     Надає методи для трансляції налаштувань від сервера до всіх клієнтів,
--     або для надсилання оновлення від клієнта-адміністратора на сервер.
RHM_SettingsSync = {}

RHM_SettingsSync.resolveUserByConnection = RH_NetworkAuth.resolveUserByConnection
RHM_SettingsSync.isConnectionMasterUser = RH_NetworkAuth.isConnectionMasterUser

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

    rhm_log(string.format("RHM [Network]: RHM: [Sync] Event sent (Motor: %s, Loss: %s)", tostring(settings.difficultyMotor or 2), tostring(settings.difficultyLoss or 2)))
end
