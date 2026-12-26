-- EN: Centralized logging utility gated behind FS25 developer warnings.
--     Provides global rh_log(...) and RH_Log.log(moduleName, message).
-- UA: Централізована утиліта логування, захищена налаштуванням Developer Warnings у FS25.
--     Надає глобальну rh_log(...) та RH_Log.log(moduleName, message).

function rh_log(...)
    if g_showDevelopmentWarnings or g_isDevelopmentVersion then
        print(...)
    end
end

RH_Log = {}

function RH_Log.log(moduleName, message)
    rh_log(string.format("RH [%s]: %s", tostring(moduleName), tostring(message)))
end

-- Temporary compatibility alias (removed in Phase 7)
RH_Debug = RH_Log
