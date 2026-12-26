-- EN: Audio sample loading, overload warnings, and clogging sound loops for rhm_Combine.
-- UA: Завантаження звуків, попередження про перевантаження та звуки забиття для rhm_Combine.

rhm_Combine = rhm_Combine or {}

---EN: Loads 2D overload alarm and clogging audio samples for the client combine.
---UA: Завантажує 2D звукові семпли тривоги перевантаження та забиття для клієнтського комбайна.
function rhm_Combine.loadSoundSamples(self, spec)
    -- AUDIO: Звуки перевантаження та навантаження молотарки (клієнт)
    spec.samples = {}
    spec._rhmAlarmTimer = 1500

    if self.isClient then
        local modDir = (g_realisticHarvestManager and g_realisticHarvestManager.modDirectory)
                    or (g_currentModDirectory)
                    or ""
        local soundXmlPath = modDir .. "sounds/rhm_sounds.xml"
        local xmlSoundFile = loadXMLFile("rhmSounds", soundXmlPath)
        if xmlSoundFile ~= nil and xmlSoundFile ~= 0 then
            local soundManager = g_soundManager
            local audioGroup = AudioGroup.VEHICLE

            -- 1. Overload alarm buzzer (audible in both 1st and 3rd person)
            if soundManager.loadSample2DFromXML then
                spec.samples.overloadAlarm = soundManager:loadSample2DFromXML(xmlSoundFile, "sounds", "overloadAlarm", modDir, 1, audioGroup)
            end
            if spec.samples.overloadAlarm == nil then
                local components = self.components or { { node = self.rootNode } }
                spec.samples.overloadAlarm = soundManager:loadSampleFromXML(xmlSoundFile, "sounds", "overloadAlarm", modDir, components, 1, AudioGroup.VEHICLE, self.i3dMappings, self)
            end

            -- 2. Clogging & clearing sound effects (loaded as 2D samples like overloadAlarm so cab/exterior attenuation never mutes them)
            local components = self.components or { { node = self.rootNode } }
            local clogSampleNames = { "clogStrain", "slipClutch", "clogJam", "feederReverse", "manualClear" }
            for _, sName in ipairs(clogSampleNames) do
                local sLoops = (sName == "clogJam") and 1 or 0
                local loadedSample = nil
                if soundManager.loadSample2DFromXML then
                    loadedSample = soundManager:loadSample2DFromXML(xmlSoundFile, "sounds", sName, modDir, sLoops, audioGroup)
                end
                if loadedSample == nil and soundManager.loadSampleFromXML then
                    loadedSample = soundManager:loadSampleFromXML(xmlSoundFile, "sounds", sName, modDir, components, sLoops, AudioGroup.VEHICLE, self.i3dMappings, self)
                end
                spec.samples[sName] = loadedSample
            end

            delete(xmlSoundFile)

            if spec.samples.overloadAlarm == nil then
                Logging.warning("RHM [Sounds]: Failed to load overload alarm audio sample for %s from %s",
                    tostring(self:getFullName()), tostring(soundXmlPath))
            else
                rhm_log(string.format("RHM [Sounds]: Initialized for %s (alarm=true, group=%s)",
                    tostring(self:getFullName()), tostring(audioGroup)))
            end
        else
            Logging.warning("RHM [Sounds]: Could not open sound XML at: %s", tostring(soundXmlPath))
        end
    end

    -- EN: Restore saved combine settings from savegame if loading a saved game
end

function rhm_Combine:updateWarnings(dt)
    -- Only for active vehicle
    if not self:getIsActiveForInput(true) then
        return
    end

    local now = g_time
    if self._rhmLastWarningTime and (now - self._rhmLastWarningTime) < 3000 then
        return
    end

    local spec_rhm = self.spec_rhm_Combine
    if spec_rhm and spec_rhm.data then
        local cState = spec_rhm.data.clogState or 0
        if cState == 3 then
            if not spec_rhm._warnedBlockedThisJam then
                spec_rhm._warnedBlockedThisJam = true
                self._rhmLastWarningTime = now
                local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
                local isRealistic = settings and settings.cloggingMode == 3
                local key = isRealistic and "rhm_clog_warn_blocked_foot" or "rhm_clog_warn_blocked_reverse"
                local fallback = isRealistic and "Thresher jammed! Exit cab and clear feeder manually!" or "Thresher jammed! Hold RShift+B to reverse feeder!"
                local msg = (g_i18n and g_i18n:hasText(key) and g_i18n:getText(key)) or fallback
                g_currentMission:showBlinkingWarning(msg, 2500)
            end
            return
        else
            spec_rhm._warnedBlockedThisJam = false
        end
    end

    local isCombineOn = self:getIsTurnedOn()
    local spec_combine = self.spec_combine
    if not spec_combine then
        return
    end

    -- Iterate attached cutters
    local cutters = rhm_Combine.getAllAttachedCutters(self, self.spec_rhm_Combine and self.spec_rhm_Combine._attachedCuttersBuffer)
    for cutter, _ in pairs(cutters) do
        local isCutterOn = cutter.getIsTurnedOn and cutter:getIsTurnedOn()
        local isLowered = rhm_Combine.getIsCutterLowered(self, cutter)

        -- CASE 1: Cutter ON but Thresher OFF (Critical)
        if isCutterOn and not isCombineOn then
            self._rhmLastWarningTime = now
            g_currentMission:showBlinkingWarning(g_i18n:getText("rhm_warning_turn_on_combine"), 2000)
            break -- Priority warning
        end

            -- CASE 2: Thresher ON but Cutter OFF and Lowered while moving (Likely forgot to turn on)
            local speed = (self.lastSpeedReal or 0) * 3600
            if isCombineOn and not isCutterOn and isLowered and speed > 1.0 then
                self._rhmLastWarningTime = now
                g_currentMission:showBlinkingWarning(g_i18n:getText("rhm_warning_turn_on_cutter"), 2000)
                break
            end
        end
    end

---Update audio feedback for engine/thresher load and crop loss (Client Side)
---EN: Plays the overload alarm sample with consistent cabin and exterior volume.
---UA: Програє звук зумера перевантаження з однаковою гучністю як у кабіні, так і ззовні.
function rhm_Combine.playAlarmSample(vehicle, spec, soundVolMultiplier)
    local alarmSample = spec.samples and spec.samples.overloadAlarm
    if not alarmSample then return end

    if soundVolMultiplier == nil and g_realisticHarvestManager and g_realisticHarvestManager.settings then
        soundVolMultiplier = g_realisticHarvestManager.settings.soundVolume
    end
    soundVolMultiplier = tonumber(soundVolMultiplier) or 1.0

    -- EN: If muted (0%), do not trigger playback
    -- UA: Якщо звук вимкнено (0%), не відтворюємо семпл
    if soundVolMultiplier <= 0.01 then
        return
    end

    -- EN: Consistent buzzer volume scaled by player's setting (0.0 to 1.0)
    -- UA: Стабільний рівень гучності зумера, масштабований налаштуванням гравця (0.0 до 1.0)
    local alarmVol = math.min(1.0, math.max(0.0, soundVolMultiplier))

    -- EN: Sync sample volume properties using forceUpdate before one-shot alarm playback
    -- UA: Синхронізуємо параметри гучності семпла з примусовим оновленням перед зумером
    rhm_Combine.applySampleVolume(alarmSample, alarmVol, nil, true)

    if g_soundManager then
        if g_soundManager.stopSample then
            g_soundManager:stopSample(alarmSample)
        end
        g_soundManager:playSample(alarmSample)
        if g_soundManager.setSampleVolume then
            g_soundManager:setSampleVolume(alarmSample, alarmVol)
        end
    end
end

function rhm_Combine:updateSounds(dt)
    local spec = self.spec_rhm_Combine
    if not spec or not spec.samples then
        return
    end

    -- EN: Check if in full-screen GUI (Map, Shop, Settings, ESC menu, Calibration GUI) or paused
    -- UA: Перевіряємо чи відкрите повноекранне меню (Карта, Магазин, Налаштування, ESC, GUI калібрування) або пауза
    local isGuiVisible = (g_gui ~= nil and g_gui.getIsGuiVisible ~= nil and g_gui:getIsGuiVisible())
    local isPaused = (g_currentMission ~= nil and g_currentMission.isPaused)

    -- Check user settings
    local alarmMode = 1 -- 1 = Smart (3 beeps), 2 = Continuous, 3 = Off
    local soundVolMultiplier = 1.0
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        local s = g_realisticHarvestManager.settings
        if s.alarmMode then
            alarmMode = s.alarmMode
        elseif s.enableAlarmSound == false then
            alarmMode = 3
        end
        if s.soundVolume ~= nil then
            soundVolMultiplier = tonumber(s.soundVolume) or 1.0
        end
    end

    -- Check ONLY if the local player is entered in this vehicle (or root/carrier in modular rigs)
    local isPlayerEntered = rhm_Combine.isLocalPlayerEntered(self)

    local isTurnedOn = false
    if self.getIsTurnedOn then
        isTurnedOn = self:getIsTurnedOn()
    end
    if not isTurnedOn and self.spec_combine and self.spec_combine.isThreshing then
        isTurnedOn = true
    end
    if not isTurnedOn and self.rootVehicle and self.rootVehicle.getIsTurnedOn then
        isTurnedOn = self.rootVehicle:getIsTurnedOn()
    end

    -- If alarm disabled, muted (0%), player not in vehicle, combine turned off, game paused, or in any GUI/menu: stop active sounds
    if alarmMode == 3 or soundVolMultiplier <= 0.01 or not isPlayerEntered or not isTurnedOn or isGuiVisible or isPaused then
        if spec.samples.overloadAlarm and g_soundManager then
            if g_soundManager.getIsSamplePlaying == nil or g_soundManager:getIsSamplePlaying(spec.samples.overloadAlarm) then
                g_soundManager:stopSample(spec.samples.overloadAlarm)
            end
        end
        spec._rhmAlarmTimer = 1500
        spec._rhmAlarmBurstCount = 0
        spec._rhmAlarmPauseTimer = 0
        return
    end

    local load = (spec.data and spec.data.load) or 0
    local loss = (spec.data and spec.data.cropLoss) or 0

    -- Cabin Warning Alarm / Buzzer (Overload >= 105% or Crop Loss >= 5.0% with Tier 2+ loss sensors)
    local isStrictTierAlarm = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.tierProgressionMode == 2)
    local hasLossSensor = (not isStrictTierAlarm) or ((spec.packageLevel or 1) >= 2)
    local isLossAlarm = hasLossSensor and (loss >= 5.0)
    local isOverloadAlarm = (load >= 105)
    local isAlarmCondition = (isOverloadAlarm or isLossAlarm)

    if not isAlarmCondition then
        -- Hysteresis reset: clear pulse tracking once machine operates safely below 100% load & <4.0% loss
        if load < 100 and loss < 4.0 then
            spec._rhmAlarmBurstCount = 0
            spec._rhmAlarmPauseTimer = 0
            spec._rhmAlarmTimer = 1500
        end
        return
    end

    if not spec.samples.overloadAlarm then
        return
    end

    spec._rhmAlarmTimer = (spec._rhmAlarmTimer or 0) + dt

    if alarmMode == 1 then
        -- SMART MODE: 3 beeps burst, then 18-second pause reminder
        spec._rhmAlarmBurstCount = spec._rhmAlarmBurstCount or 0
        spec._rhmAlarmPauseTimer = spec._rhmAlarmPauseTimer or 0

        if spec._rhmAlarmPauseTimer > 0 then
            spec._rhmAlarmPauseTimer = spec._rhmAlarmPauseTimer - dt
            return
        end

        -- Interval between beeps in burst: 1800ms
        if spec._rhmAlarmTimer >= 1800 then
            spec._rhmAlarmTimer = 0
            spec._rhmAlarmBurstCount = spec._rhmAlarmBurstCount + 1

            rhm_Combine.playAlarmSample(self, spec, soundVolMultiplier)

            if spec._rhmAlarmBurstCount >= 3 then
                -- 3 beeps completed -> pause for 18 seconds before a single gentle reminder
                spec._rhmAlarmPauseTimer = 18000
                spec._rhmAlarmBurstCount = 2 -- next time, only 1 reminder beep
            end
        end
    elseif alarmMode == 2 then
        -- CONTINUOUS MODE: beeps every 2.4s as long as condition persists
        if spec._rhmAlarmTimer >= 2400 then
            spec._rhmAlarmTimer = 0
            rhm_Combine.playAlarmSample(self, spec, soundVolMultiplier)
        end
    end
end

function rhm_Combine.applySampleVolume(sample, targetVol, pitchScale, forceUpdate)
    if sample == nil then return end
    local v = math.min(1.0, math.max(0.0, tonumber(targetVol) or 1.0))
    local p = (pitchScale ~= nil) and tonumber(pitchScale) or sample.pitchScale or 1.0
    if not forceUpdate and sample._rhmLastAppliedVol ~= nil
        and math.abs(sample._rhmLastAppliedVol - v) < 0.005
        and math.abs((sample._rhmLastAppliedPitch or 1.0) - p) < 0.005 then
        return
    end
    sample._rhmLastAppliedVol = v
    sample._rhmLastAppliedPitch = p
    sample.volume = v
    sample.originalVolume = v
    sample.volumeIndoor = v
    sample.originalVolumeIndoor = v
    sample.volumeOutdoor = v
    sample.originalVolumeOutdoor = v
    sample.volumeScale = v
    sample.currentVolume = v
    sample.targetVolume = v
    if pitchScale ~= nil then
        sample.pitchScale = p
    end
    if g_soundManager then
        if RHM_DiagnosticTool and RHM_DiagnosticTool.isPerfEnabled == true then
            RHM_DiagnosticTool.perfCount("sampleAttr", 1)
        end
        if g_soundManager.setSampleVolume then
            g_soundManager:setSampleVolume(sample, v)
        end
        if g_soundManager.setSampleVolumeScale then
            g_soundManager:setSampleVolumeScale(sample, v)
        end
        if g_soundManager.updateSampleAttributes then
            g_soundManager:updateSampleAttributes(sample, true)
        end
    end
end

---EN: Updates clogging mechanical strain, slip clutch, jam, and feeder reverse sounds (client side).
function rhm_Combine.updateClogSounds(vehicle, spec, dt)
    if not spec or not spec.samples or not g_soundManager then
        return
    end

    local isGuiVisible = (g_gui ~= nil and g_gui.getIsGuiVisible ~= nil and g_gui:getIsGuiVisible())
    local isPaused = (g_currentMission ~= nil and g_currentMission.isPaused)

    local soundVolMultiplier = 1.0
    local cloggingEnabled = true
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        local s = g_realisticHarvestManager.settings
        if s.soundVolume ~= nil then
            soundVolMultiplier = tonumber(s.soundVolume) or 1.0
        end
        if s.cloggingMode == 1 then
            cloggingEnabled = false
        end
    end

    local isPlayerEntered = rhm_Combine.isLocalPlayerEntered(vehicle)

    local samples = spec.samples
    local function stopLoop(s)
        if s and g_soundManager.getIsSamplePlaying and g_soundManager:getIsSamplePlaying(s) then
            g_soundManager:stopSample(s)
        end
    end

    local function syncLoop(s, shouldPlay, relVol, pitchScale)
        if not s then return end
        if shouldPlay then
            local vol = math.min(1.0, math.max(0.0, (relVol or 1.0) * soundVolMultiplier))
            if not (g_soundManager.getIsSamplePlaying and g_soundManager:getIsSamplePlaying(s)) then
                rhm_Combine.applySampleVolume(s, vol, pitchScale or 1.0, true)
                g_soundManager:playSample(s)
            else
                rhm_Combine.applySampleVolume(s, vol, pitchScale or 1.0, false)
            end
        else
            stopLoop(s)
        end
    end

    local data = spec.data or {}
    local clogLevel = data.clogLevel or 0
    local clogState = data.clogState or 0

    if not cloggingEnabled or soundVolMultiplier <= 0.01 or isGuiVisible or isPaused or not isPlayerEntered then
        stopLoop(samples.clogStrain)
        stopLoop(samples.slipClutch)
        stopLoop(samples.feederReverse)
        spec._prevClientClogState = clogState
        return
    end

    local isReversing = (data.isClogReversing == true) or (spec.isHoldingReverseFeeder == true and ((vehicle.getLastSpeed and vehicle:getLastSpeed()) or 0) < 1.2)

    -- Trigger one-shot jam thud on transition into STATE_BLOCKED
    if clogState == 3 and (spec._prevClientClogState or 0) < 3 and samples.clogJam then
        local jamVol = math.min(1.0, math.max(0.0, soundVolMultiplier))
        if g_soundManager.stopSample then g_soundManager:stopSample(samples.clogJam) end
        rhm_Combine.applySampleVolume(samples.clogJam, jamVol, 1.0, true)
        g_soundManager:playSample(samples.clogJam)
    end
    spec._prevClientClogState = clogState

    syncLoop(samples.feederReverse, isReversing and clogLevel > 0, 0.95, 1.0)
    syncLoop(samples.slipClutch, (not isReversing) and (clogState == 2), 0.95, 1.0 + math.min(0.12, math.max(0, (clogLevel - 65) / 35) * 0.12))
    local strainVol = math.min(0.90, 0.35 + ((clogLevel - 35) / 30) * 0.55)
    local strainPitch = 0.96 + math.min(0.10, (clogLevel - 35) / 30 * 0.10)
    syncLoop(samples.clogStrain, (not isReversing) and (clogState == 1) and (clogLevel >= 35), strainVol, strainPitch)
end
