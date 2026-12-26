-- EN: Single source of truth for server & client settings schema, types, bounds, and defaults.
--     Used identically by XML persistence (RHM_SettingsManager) and MP sync (RHM_SettingsSyncEvent).
--     IMPORTANT: Array ordering in SERVER_SETTINGS MUST remain synchronized between server & client.
-- UA: Єдине джерело істини для схеми, типів, меж і дефолтів серверних та клієнтських налаштувань.
--     Використовується однаково в XML-збереженні та MP-синхронізації.

RH_SettingsSchema = {}

RH_SettingsSchema.XMLTAG = "realisticHarvestManager"

-- Exact server setting order (21 settings)
RH_SettingsSchema.SERVER_SETTINGS = {
    "difficultyMotor",
    "difficultyLoss",
    "aiHelperTuning",
    "tierProgressionMode",
    "autoResetTripMode",
    "enableSpeedLimit",
    "speedGovernorMode",
    "enableUnloadingLoad",
    "enableCropLoss",
    "grainQualityMode",
    "enableWearLoss",
    "enableSlopeLoss",
    "enableWeedLoad",
    "enableWeedSlowdown",
    "enableIndependentLaunch",
    "enableMoisture",
    "moistureSource",
    "cloggingMode",
    "clogSensitivity",
    "clogFactors",
    "clogAutoSlowdown",
}

-- Exact client setting order (17 settings)
RH_SettingsSchema.CLIENT_SETTINGS = {
    "showHUD",
    "showYield",
    "showLoad",
    "showProductivity",
    "showCropLoss",
    "showSpeed",
    "showMoisture",
    "hudPosX",
    "hudPosY",
    "hudDocked",
    "unitSystem",
    "hudStyle",
    "hudLayout",
    "enableAlarmSound",
    "alarmMode",
    "soundVolume",
    "enableTutorials",
}

-- Integer server settings -> maximum valid enum value (min is always 1)
RH_SettingsSchema.SERVER_INT_MAX = {
    difficultyMotor = 3,
    difficultyLoss = 3,
    grainQualityMode = 3,
    aiHelperTuning = 3,
    tierProgressionMode = 2,
    autoResetTripMode = 3,
    speedGovernorMode = 3,
    moistureSource = 2,
    cloggingMode = 3,
    clogSensitivity = 3,
    clogFactors = 2,
}

RH_SettingsSchema.CLIENT_INT_KEYS = {
    unitSystem = true,
    alarmMode = true,
    hudStyle = true,
    hudLayout = true,
}

RH_SettingsSchema.CLIENT_FLOAT_KEYS = {
    hudPosX = true,
    hudPosY = true,
    soundVolume = true,
}

RH_SettingsSchema.DEFAULTS = {
    difficultyMotor = 2,
    difficultyLoss = 2,
    aiHelperTuning = 1,
    tierProgressionMode = 1,
    autoResetTripMode = 1,
    showHUD = true,
    showYield = true,
    showLoad = true,
    showProductivity = true,
    showCropLoss = true,
    showSpeed = true,
    hudDocked = true,
    enableSpeedLimit = true,
    speedGovernorMode = 1,
    enableUnloadingLoad = true,
    enableCropLoss = true,
    grainQualityMode = 3,
    enableWearLoss = true,
    enableSlopeLoss = true,
    enableWeedLoad = true,
    enableWeedSlowdown = true,
    enableIndependentLaunch = true,
    enableMoisture = true,
    moistureSource = 1,
    cloggingMode = 2,
    clogSensitivity = 2,
    clogFactors = 2,
    clogAutoSlowdown = true,
    showMoisture = true,
    enableAlarmSound = true,
    alarmMode = 1,
    soundVolume = 1.0,
    enableTutorials = true,
    unitSystem = 1,
    hudStyle = 2,
    hudLayout = 1,
}

local SERVER_KEY_SET = {}
for _, key in ipairs(RH_SettingsSchema.SERVER_SETTINGS) do
    SERVER_KEY_SET[key] = true
end

function RH_SettingsSchema.isServerSetting(name)
    return SERVER_KEY_SET[name] == true
end
