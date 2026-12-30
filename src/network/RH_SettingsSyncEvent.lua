-- EN: Network event used to synchronize server-side settings (difficulty, toggles) between server and all clients.
--     Sent by an admin client to the server, then the server rebroadcasts to all other clients.
-- UA: Мережева подія для синхронізації серверних налаштувань (складність, перемикачі) між сервером і клієнтами.
--     Надсилається клієнтом-адміністратором на сервер, після чого сервер ретранслює всім іншим клієнтам.
RH_SettingsSyncEvent = {}
local SettingsSyncEvent_mt = Class(RH_SettingsSyncEvent, Event)

InitEventClass(RH_SettingsSyncEvent, "RH_SettingsSyncEvent")

local integerSettings = RH_SettingsSchema.SERVER_INT_MAX

local function isServerSetting(name)
    return RH_SettingsSchema.isServerSetting(name)
end

function RH_SettingsSyncEvent.emptyNew()
    return Event.new(SettingsSyncEvent_mt)
end

function RH_SettingsSyncEvent.new(settings, settingName)
    local self = RH_SettingsSyncEvent.emptyNew()
    self.settingName = settingName or ""
    for _, key in ipairs(RH_SettingsManager.SERVER_SETTINGS) do
        self[key] = settings[key]
    end
    return self
end

function RH_SettingsSyncEvent:writeStream(streamId, connection)
    streamWriteString(streamId, self.settingName)
    for _, key in ipairs(RH_SettingsManager.SERVER_SETTINGS) do
        if self.settingName == "" or self.settingName == key then
            if integerSettings[key] then
                local iv = self[key]
                streamWriteUInt8(streamId, (type(iv) == "number") and iv or 1)
            else
                streamWriteBool(streamId, self[key] == true)
            end
        end
    end
end

function RH_SettingsSyncEvent:readStream(streamId, connection)
    self.settingName = streamReadString(streamId) or ""
    for _, key in ipairs(RH_SettingsManager.SERVER_SETTINGS) do
        if self.settingName == "" or self.settingName == key then
            if integerSettings[key] then
                self[key] = streamReadUInt8(streamId)
            else
                self[key] = streamReadBool(streamId)
            end
        end
    end
    self:run(connection)
end

function RH_SettingsSyncEvent:run(connection)
    local manager = g_realisticHarvestManager
    local settings = manager and manager.settings
    if not settings then return end
    local name = self.settingName or ""
    if name ~= "" and not isServerSetting(name) then return end

    local isServer = g_currentMission:getIsServer()
    if isServer then
        if not connection or connection:getIsServer() then return end
        if not RH_NetworkAuth.isConnectionMasterUser(connection) then
            rh_log("RH [Network]: RH_SettingsSyncEvent rejected (connection is not master user)")
            return
        end
        for _, key in ipairs(RH_SettingsManager.SERVER_SETTINGS) do
            if (name == "" or name == key) and integerSettings[key] then
                local value = self[key]
                local maxVal = integerSettings[key]
                if type(value) ~= "number" or value < 1 or value > maxVal or value % 1 ~= 0 then return end
            end
        end
    elseif not connection or not connection:getIsServer() then
        return
    end

    for _, key in ipairs(RH_SettingsManager.SERVER_SETTINGS) do
        if name == "" or name == key then settings[key] = self[key] end
    end
    if (name == "" or name == "autoResetTripMode") and manager.harvestTracker then
        for _, farm in pairs(manager.harvestTracker.farms or {}) do
            if farm.farmSettings then
                farm.farmSettings.autoResetMode = settings.autoResetTripMode
                farm.farmSettings.autoResetOnFieldChange = settings.autoResetTripMode ~= 3
            end
        end
    end
    if (name == "" or name == "enableIndependentLaunch") and RH_Settings and RH_Settings.refreshAllCutterLaunchStates then
        RH_Settings.refreshAllCutterLaunchStates()
    end
    if (name == "" or name == "moistureSource" or name == "enableMoisture") and RH_Settings and RH_Settings.refreshAllCombineMoistureTelemetry then
        RH_Settings.refreshAllCombineMoistureTelemetry()
    end
    if (name == "" or name == "tierProgressionMode") and manager.hud then
        manager.hud.cachedCells = nil
    end

    if isServer then
        manager.settingsManager:saveServerSettings(settings)
        -- Include the requester: only the server's accepted values are authoritative.
        g_server:broadcastEvent(RH_SettingsSyncEvent.new(settings, name))
    end
    if RH_SettingsUI and RH_SettingsUI.refreshUI then RH_SettingsUI.refreshUI(settings) end
end
