-- EN: Overwritten engine/physics hooks (speed limit, motor load, threshing gates) for rhm_Combine.
-- UA: Перевизначені фізичні хуки (ліміт швидкості, навантаження двигуна, обмолот) для rhm_Combine.

rhm_Combine = rhm_Combine or {}

-- EN: Override for getSpeedLimit. Returns a dynamically calculated speed cap from RHM_LoadCalculator
--     that maintains ~90% engine load target. Disabled on clients (uses synced recommendedSpeed).
--     Respects the Arcade difficulty mode (no speed limiting), the enableSpeedLimit setting,
--     and only activates when the cutter is actually lowered and working.
-- UA: Перевизначення getSpeedLimit. Повертає динамічний ліміт швидкості від RHM_LoadCalculator
--     який підтримує ~90% навантаження двигуна. Вимкнено на клієнтах (використовує synced recommendedSpeed).
--     Поважає режим складності Arcade (без обмеження швидкості), налаштування enableSpeedLimit,
--     та активується лише коли жатка реально опущена і працює.
function rhm_Combine:getSpeedLimit(superFunc, onlyIfWorking)
    local spec = self.spec_rhm_Combine

    -- EN: Call original to get the game's base speed limit and check flag.
    -- UA: Викликаємо оригінал щоб отримати базовий ліміт швидкості гри і прапорець перевірки.
    local limit, doCheckSpeedLimit = superFunc(self, onlyIfWorking)

    -- EN: If spec not initialized or not genuine RHM combine, return original limit unchanged.
    -- UA: Якщо spec не ініціалізований або не є справжнім комбайном RHM, повертаємо оригінальний ліміт без змін.
    if not spec or not spec.loadCalculator or spec.isRhmCombine ~= true then
        return limit, doCheckSpeedLimit
    end

    -- EN: Skip speed limiting if the thresher is off.
    -- UA: Пропускаємо обмеження швидкості якщо молотарка вимкнена.
    local isTurnedOn = (self.getIsTurnedOn and self:getIsTurnedOn())
        or (self.spec_combine and self.spec_combine.isThreshing)
        or (self.rootVehicle and self.rootVehicle.getIsTurnedOn and self.rootVehicle:getIsTurnedOn())
    if not isTurnedOn then
        spec.isSpeedLimitActive = false
        return limit, doCheckSpeedLimit
    end

    -- EN: If driving in reverse, harvesters NEVER harvest. Return vanilla limit immediately.
    --     Prevents transmission oscillation and jerking while backing up.
    -- UA: При русі заднім ходом комбайн НІКОЛИ не косить. Одразу повертаємо ванільний ліміт.
    --     Запобігає смиканню та розгойдуванню трансмісії при їзді назад.
    if rhm_Combine.getIsVehicleReversing(self) then
        spec.isSpeedLimitActive = false
        return limit, doCheckSpeedLimit
    end

    -- EN: CRITICAL FIX: Check if the cutter is actually WORKING (not just attached).
    --     Uses unified ground-truth checks from rhm_Combine.getIsCutterWorking.
    -- UA: КРИТИЧНЕ ВИПРАВЛЕННЯ: Перевіряємо чи жатка дійсно ПРАЦЮЄ (не просто прикріплена).
    --     Використовує уніфіковані фізичні перевірки з rhm_Combine.getIsCutterWorking.
    local spec_combine = self.spec_combine
    local isHelperTurning = rhm_Combine.getIsHelperTurning(self)
    if isHelperTurning then
        spec.isSpeedLimitActive = false
        return limit, doCheckSpeedLimit
    end

    local cutterIsWorking, isAnyCutterLowered = rhm_Combine.getIsCutterWorking(self)
    local isThreshing = (self.getIsTurnedOn and self:getIsTurnedOn()) or (spec_combine and spec_combine.isThreshing)
    local isCutterGraceActive = (not isHelperTurning) and (not cutterIsWorking) and isThreshing and isAnyCutterLowered
        and ((spec._rhmCutterDisengagedTime or spec._rhmClientDisengagedTime or 0) < 2.0)
        and (spec._rhmSmoothedMotorLimit ~= nil or (spec.data and spec.data.recommendedSpeed and spec.data.recommendedSpeed > 0))

    -- EN: If the cutter is NOT working and the handover/turn grace period has expired, release speed limit immediately.
    -- UA: Якщо жатка НЕ працює і пільговий період передачі керування/розвороту вичерпано - знімаємо обмеження відразу.
    if not cutterIsWorking and not isCutterGraceActive then
        spec.isSpeedLimitActive = false
        return limit, doCheckSpeedLimit
    end

    -- EN: Check if speed limiting is enabled in settings (clogging slowdown at >=65% when clogAutoSlowdown is on, or at 100% hard jam).
    -- UA: Перевіряємо чи увімкнено обмеження швидкості в налаштуваннях (авто-гальмування від забивання >=65% діє коли увімкнено перемикач, або при 100% клині).
    local settingsLimit = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local clogLvlForLimit = ((spec.data and spec.data.clogLevel) or (spec.cloggingSystem and spec.cloggingSystem.clogLevel) or 0)
    local autoSlowSetting = (not settingsLimit) or (settingsLimit.clogAutoSlowdown ~= false)
    local antiSlugForLimit = (spec.packageLevel or 1) >= 4
        and (spec.combineMemory ~= nil and spec.combineMemory.antiSlugEnabled == true)
        and (not settingsLimit or (settingsLimit.cloggingMode or 2) > 1)
        and clogLvlForLimit >= 20.0
    local isClogSlowdown = (clogLvlForLimit >= 100.0) or (autoSlowSetting and clogLvlForLimit >= 65.0) or antiSlugForLimit
    if settingsLimit and not isClogSlowdown then
        if not settingsLimit.enableSpeedLimit then
            spec.isSpeedLimitActive = false
            return limit, doCheckSpeedLimit
        end

        -- EN: In Arcade difficulty mode, don't limit speed (like vanilla game).
        -- UA: В режимі складності Arcade не обмежуємо швидкість (як у ванільній грі).
        if settingsLimit.difficultyMotor == 1 then -- DIFFICULTY_ARCADE
            spec.isSpeedLimitActive = false
            return limit, doCheckSpeedLimit
        end
    end

    -- EN: Resolve primary attached cutter without table allocations (preserving currentCutter when still attached).
    -- UA: Визначаємо основну приєднану жатку без алокацій таблиць (зберігаючи currentCutter, якщо вона ще приєднана).
    local firstAttachedCutter = nil
    if spec_combine and spec_combine.attachedCutters then
        if spec.currentCutter and spec_combine.attachedCutters[spec.currentCutter] then
            firstAttachedCutter = spec.currentCutter
        else
            firstAttachedCutter = next(spec_combine.attachedCutters)
        end
    end
    if firstAttachedCutter == nil then
        local cutters = rhm_Combine.getAllAttachedCutters(self, spec._attachedCuttersBuffer)
        if spec.currentCutter and cutters[spec.currentCutter] then
            firstAttachedCutter = spec.currentCutter
        else
            firstAttachedCutter = next(cutters)
        end
    end

    -- EN: If the cutter changed, reset genuineSpeedLimit to recalibrate for the new header's speed range.
    -- UA: Якщо жатка змінилась, скидаємо genuineSpeedLimit для рекалібрування під новий діапазон швидкостей.
    if firstAttachedCutter ~= spec.currentCutter and firstAttachedCutter ~= nil then
        spec.currentCutter = firstAttachedCutter
        spec.loadCalculator.genuineSpeedLimit = -1 -- EN: Reset to initial value / UA: Скидаємо до початкового значення
        spec.loadCalculator.vanillaWorkingSpeed = nil
    end

    -- EN: Cache genuine working speed ceiling from header design specs or highest valid game limit.
    --     Permits genuineSpeedLimit to rise if external dynamic modifiers initially returned a depressed crawl limit.
    -- UA: Кешуємо справжню межу робочої швидкості з жатки або найвищого валідного ліміту гри,
    --     дозволяючи genuineSpeedLimit піднятись, якщо початково був занижений зовнішнім модифікатором.
    local headerDesignSpeed = nil
    if firstAttachedCutter ~= nil then
        if firstAttachedCutter.spec_cutter and firstAttachedCutter.spec_cutter.maxWorkingSpeed then
            headerDesignSpeed = firstAttachedCutter.spec_cutter.maxWorkingSpeed
        elseif firstAttachedCutter.speedLimit and firstAttachedCutter.speedLimit > 0 and firstAttachedCutter.speedLimit < 50 then
            headerDesignSpeed = firstAttachedCutter.speedLimit
        end
    end

    if limit ~= nil and limit ~= math.huge and limit > 0 then
        if spec.loadCalculator.genuineSpeedLimit == -1 then
            local initialLimit = (headerDesignSpeed and headerDesignSpeed > limit and headerDesignSpeed < 50) and headerDesignSpeed or limit
            spec.loadCalculator:setGenuineSpeedLimit(initialLimit, initialLimit)
        elseif limit > spec.loadCalculator.genuineSpeedLimit and limit < 50 then
            spec.loadCalculator.genuineSpeedLimit = limit
            spec.loadCalculator.vanillaWorkingSpeed = limit
        end
    end

    -- EN: MULTIPLAYER FIX: RHM_LoadCalculator only runs on the server.
    --     Clients must use the synced spec.data.recommendedSpeed value.
    -- UA: ВИПРАВЛЕННЯ МУЛЬТИПЛЕЕРА: RHM_LoadCalculator оновлюється лише на сервері.
    --     Клієнти повинні використовувати синхронізоване значення spec.data.recommendedSpeed.
    if not self.isServer then
        -- CLIENT: Use synced value from server
        if spec.data and spec.data.recommendedSpeed and spec.data.recommendedSpeed > 0 then
            local syncedLimit = spec.data.recommendedSpeed
            if syncedLimit < limit then
                spec.isSpeedLimitActive = true
                limit = syncedLimit
            else
                spec.isSpeedLimitActive = false
            end
        end

        return limit, doCheckSpeedLimit
    end

    -- === SERVER: Continue with normal RHM_LoadCalculator logic ===
    -- EN: Prefer smoothed hydrostatic limit so AI helpers and cruise control never experience discontinuous steps
    -- UA: Надаємо перевагу згладженому гідростатичному ліміту щоб помічники і круїз-контроль не отримували ривків
    local calculatedLimit = spec._rhmSmoothedMotorLimit or spec.loadCalculator:getSpeedLimit()

    -- EN: ALWAYS apply the calculated limit, BUT NEVER exceed vanilla game limits (ModHub requirement).
    --     This ensures specialized harvesters don't exceed their base operating speed.
    -- UA: ЗАВЖДИ застосовуємо розрахований ліміт, АЛЕ НІКОЛИ не перевищуємо ванільні ліміти гри (вимога ModHub).
    --     Це гарантує, що спеціалізовані комбайни не перевищують свою базову робочу швидкість.
    spec.isSpeedLimitActive = true

    -- MODHUB FIX: Cap speed to the game's actual base limit
    limit = math.min(limit, calculatedLimit)

    -- Логуємо тільки коли РЕАЛЬНО обмежуємо
    if not self._lastLimitLog or math.abs(self._lastLimitLog - limit) > 0.5 then
        -- Logging.info("RHM: [getSpeedLimit] *** LIMITING SPEED to %.1f km/h (load: %.1f%%) ***", 
        --     limit, engineLoad)
        self._lastLimitLog = limit
    end

    return limit, doCheckSpeedLimit
end

-- EN: Override for getCanBeTurnedOn. Blocks thresher start if any attached cutter is not ready
--     (e.g. a folded header that hasn't been unfolded). Falls back to vanilla logic if no cutters.
-- UA: Перевизначення getCanBeTurnedOn. Блокує запуск молотарки якщо будь-яка прикріплена жатка
--     не готова (напр. складена жатка що не розкладена). Повертається до ванільної логіки без жаток.
function rhm_Combine:getCanBeTurnedOn(superFunc)
    local spec_rhm = self.spec_rhm_Combine
    if spec_rhm then
        local cState = (spec_rhm.cloggingSystem and spec_rhm.cloggingSystem:getState()) or (spec_rhm.data and spec_rhm.data.clogState) or 0
        if cState == 3 then
            if self.isClient and g_currentMission and g_currentMission.showBlinkingWarning and self.getIsActiveForInput and self:getIsActiveForInput(true) then
                local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
                local isRealistic = settings and settings.cloggingMode == 3
                local key = isRealistic and "rhm_clog_warn_blocked_foot" or "rhm_clog_warn_blocked_reverse"
                local fallback = isRealistic and "Thresher jammed! Exit cab and clear feeder manually!" or "Thresher jammed! Hold RShift+B to reverse feeder!"
                local msg = (g_i18n and g_i18n:hasText(key) and g_i18n:getText(key)) or fallback
                g_currentMission:showBlinkingWarning(msg, 2500)
            end
            return false
        end
    end

    local spec_combine = self.spec_combine
    if not spec_combine then
        return superFunc(self)
    end

    -- EN: Check Independent Launch setting from manager.
    -- UA: Перевіряємо налаштування Незалежного Запуску.
    local isIndependentLaunchEnabled = true
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isIndependentLaunchEnabled = g_realisticHarvestManager.settings.enableIndependentLaunch
    end

    -- EN: If Independent Launch is enabled, combine thresher can turn on freely without waiting for cutter.
    -- UA: Якщо Незалежний Запуск увімкнений, комбайн може вільно запускати молотарку без блокування від жатки (Manual Attach).
    if isIndependentLaunchEnabled then
        return superFunc(self)
    end

    -- EN: No cutters attached — use vanilla logic.
    -- EN: If Independent Launch is disabled (classic combined mode), check each attached cutter.
    -- UA: Якщо Незалежний Запуск вимкнений, перевіряємо готовність прикріплених жаток.
    local cutters = rhm_Combine.getAllAttachedCutters(self, self.spec_rhm_Combine and self.spec_rhm_Combine._attachedCuttersBuffer)
    for cutter, _ in pairs(cutters) do
        if cutter ~= self and cutter.getCanBeTurnedOn ~= nil then
            if not cutter:getCanBeTurnedOn() then
                return false
            end
        end
    end

    return superFunc(self)
end

-- EN: Override for getMotorLoadPercentage. Exposes the RHM dynamic engine load (0.0..1.0)
--     to standard engine telemetry, cab dashboards, and external display bridges.
-- UA: Перевизначення getMotorLoadPercentage. Передає динамічне навантаження двигуна RHM (0.0..1.0)
--     у стандартну телеметрію двигуна, прилади кабіни та зовнішні інтерфейси відображення.
function rhm_Combine:getMotorLoadPercentage(superFunc)
    local vanillaLoad = superFunc(self) or 0
    local spec = self.spec_rhm_Combine
    if spec and spec.isRhmCombine and spec.data and spec.data.load and spec.data.load > 0 then
        local rhmLoad = math.max(0, math.min(1.0, spec.data.load / 100.0))
        if rhmLoad > vanillaLoad then
            return rhmLoad
        end
    end
    return vanillaLoad
end

-- EN: Override for updateVehiclePhysics. When the thresher suffers a 100% hard blockage (clogState == 3),
--     forcibly disengages cruise control and brakes forward motion to a full stop (0 km/h),
--     while still allowing the player to back up in reverse if needed.
-- UA: Перевизначення updateVehiclePhysics. При повному клині молотарки на 100% (clogState == 3)
--     примусово вимикає круїз-контроль та гальмує рух уперед до повної зупинки (0 км/год),
--     залишаючи можливість здати назад заднім ходом.
function rhm_Combine:updateVehiclePhysics(superFunc, axisForward, axisSide, doHandbrake, dt)
    local spec_rhm = self.spec_rhm_Combine
    if not (spec_rhm and spec_rhm.isRhmCombine) and self.getAttachedImplements ~= nil then
        local implList = self:getAttachedImplements()
        if implList ~= nil then
            for i = 1, #implList do
                local obj = implList[i] and implList[i].object
                if obj and obj.spec_rhm_Combine and obj.spec_rhm_Combine.isRhmCombine then
                    spec_rhm = obj.spec_rhm_Combine
                    break
                end
            end
        end
    end
    if spec_rhm and spec_rhm.isRhmCombine then
        local cState = (spec_rhm.cloggingSystem and spec_rhm.cloggingSystem.clogState) or (spec_rhm.data and spec_rhm.data.clogState) or 0
        if cState == 3 then
            if self.setCruiseControlState ~= nil and self.getCruiseControlState ~= nil and Drivable ~= nil then
                if self:getCruiseControlState() ~= Drivable.CRUISECONTROL_STATE_OFF then
                    self:setCruiseControlState(Drivable.CRUISECONTROL_STATE_OFF, true)
                end
            end
            local wantsForward, wantsReverse, _, motor = rhm_Combine.getDriveDirectionIntent(self, axisForward)
            local speedKmh = (self.getLastSpeed and self:getLastSpeed()) or 0
            local isMovingForwardNow = (self.movingDirection or 0) > 0 and speedKmh > 0.25
            if wantsReverse and not isMovingForwardNow then
                if motor and motor.getSpeedLimit and motor.setSpeedLimit then
                    local curLim = motor:getSpeedLimit()
                    if curLim ~= nil and curLim < 2.0 then
                        motor:setSpeedLimit(math.huge)
                    end
                end
            elseif wantsForward or isMovingForwardNow then
                axisForward = 0
                doHandbrake = true
            end
        end
    end
    return superFunc(self, axisForward, axisSide, doHandbrake, dt)
end

-- EN: Override for startThreshing. Conditionally starts attached cutters based on settings.
--     If Independent Launch is enabled: cutters only auto-start for AI (not the player).
--     If Independent Launch is disabled: cutters always auto-start (classic vanilla behavior).
--     Always plays threshing animations and sounds regardless of cutter start logic.
-- UA: Перевизначення startThreshing. Умовно запускає прикріплені жатки залежно від налаштувань.
--     Якщо Незалежний Запуск увімкнений: жатки автоматично запускаються лише для AI (не для гравця).
--     Якщо Незалежний Запуск вимкнений: жатки завжди запускаються автоматично (класична ванільна поведінка).
--     Завжди відтворює анімації та звуки молотарки незалежно від логіки запуску жатки.
function rhm_Combine:startThreshing(superFunc)
    local spec_combine = self.spec_combine
    if not spec_combine then
        return superFunc(self)
    end

    -- EN: Read Independent Launch setting from manager.
    -- UA: Читаємо налаштування Незалежного Запуску з менеджера.
    local isIndependentLaunchEnabled = false
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isIndependentLaunchEnabled = g_realisticHarvestManager.settings.enableIndependentLaunch
    end

    -- EN: Cutter start logic:
    --     - Independent launch OFF → always start cutters (vanilla behavior)
    --     - Independent launch ON  → only start for AI workers
    -- UA: Логіка запуску жатки:
    --     - Незалежний запуск ВИМКНЕНИЙ → завжди запускаємо жатки (ванільна поведінка)
    --     - Незалежний запуск УВІМКНЕНИЙ → запускаємо лише для AI
    local isAIActive = rhm_Combine.isAiWorkerActive(self)
    local shouldStartCutters = (not isIndependentLaunchEnabled) or (isIndependentLaunchEnabled and isAIActive)

    if shouldStartCutters then
        -- EN: Start cutters — always for AI, for player only when Independent Launch is disabled.
        -- UA: Запускаємо жатки — завжди для AI, для гравця лише коли Незалежний Запуск вимкнений.
        local cutters = rhm_Combine.getAllAttachedCutters(self, self.spec_rhm_Combine and self.spec_rhm_Combine._attachedCuttersBuffer)
        for cutter, _ in pairs(cutters) do
            if type(cutter) == "table" and cutter ~= self then
                local isFolded = rhm_Combine.isCutterFoldedForTransit(self, cutter)
                if not isFolded and cutter.setIsTurnedOn then
                    cutter:setIsTurnedOn(true, true)
                end
            end
        end
    end

    spec_combine.isThreshing = true

    -- Анімації та звуки молотарки (завжди)
    if spec_combine.threshingStartAnimation ~= nil and self.playAnimation ~= nil then
        self:playAnimation(spec_combine.threshingStartAnimation, spec_combine.threshingStartAnimationSpeedScale, self:getAnimationTime(spec_combine.threshingStartAnimation), true)
    end

    if self.isClient then
        g_soundManager:stopSample(spec_combine.samples.stop)
        g_soundManager:stopSample(spec_combine.samples.work)
        g_soundManager:playSample(spec_combine.samples.start)
        g_soundManager:playSample(spec_combine.samples.work, 0, spec_combine.samples.start)
    end

    SpecializationUtil.raiseEvent(self, "onStartThreshing")
end

-- EN: Override for stopThreshing. Stops threshing sounds/animations and disables fill mode.
--     Does NOT stop cutters automatically (player controls them independently via Independent Launch).
-- UA: Перевизначення stopThreshing. Зупиняє звуки/анімації молотарки та вимикає режим наповнення.
--     НЕ вимикає жатки автоматично (гравець керує ними незалежно через Незалежний Запуск).
function rhm_Combine:stopThreshing(superFunc)
    local spec_combine = self.spec_combine
    if not spec_combine then
        return superFunc(self)
    end

    if self.isClient then
        g_soundManager:stopSample(spec_combine.samples.start)
        g_soundManager:stopSample(spec_combine.samples.work)
        g_soundManager:playSample(spec_combine.samples.stop)

        local spec_rhm = self.spec_rhm_Combine
        if spec_rhm and spec_rhm.samples and spec_rhm.samples.overloadAlarm and g_soundManager then
            g_soundManager:stopSample(spec_rhm.samples.overloadAlarm)
        end
    end

    self:setCombineIsFilling(false, false, true)
    local isFull = self:getCombineFillLevelPercentage() > 0.999
    if isFull and self.rootVehicle.setCruiseControlState ~= nil then
        self.rootVehicle:setCruiseControlState(Drivable.CRUISECONTROL_STATE_OFF)
    end

    spec_combine.isThreshing = false

    -- EN: Cutter stop logic:
    --     - Independent launch OFF -> always stop cutters (classic vanilla behavior)
    --     - Independent launch ON  -> stop cutters for AI workers, but leave manual control for player
    -- UA: Логіка зупинки жатки:
    --     - Незалежний запуск ВИМКНЕНИЙ -> завжди вимикаємо жатки (класична ванільна поведінка)
    --     - Незалежний запуск УВІМКНЕНИЙ -> вимикаємо для AI помічників, але зберігаємо роздільне керування для гравця
    local isIndependentLaunchEnabled = false
    if g_realisticHarvestManager and g_realisticHarvestManager.settings then
        isIndependentLaunchEnabled = g_realisticHarvestManager.settings.enableIndependentLaunch
    end
    local isAIActive = rhm_Combine.isAiWorkerActive(self)
    local shouldStopCutters = (not isIndependentLaunchEnabled) or (isIndependentLaunchEnabled and isAIActive)

    if shouldStopCutters then
        local cutters = rhm_Combine.getAllAttachedCutters(self, self.spec_rhm_Combine and self.spec_rhm_Combine._attachedCuttersBuffer)
        for cutter, _ in pairs(cutters) do
            if type(cutter) == "table" and cutter.setIsTurnedOn ~= nil then
                cutter:setIsTurnedOn(false, true)
            end
        end
    end

    if spec_combine.threshingStartAnimation ~= nil and self.playAnimation ~= nil then
        self:playAnimation(spec_combine.threshingStartAnimation, -spec_combine.threshingStartAnimationSpeedScale, self:getAnimationTime(spec_combine.threshingStartAnimation), true)
    end

    SpecializationUtil.raiseEvent(self, "onStopThreshing")
end

-- EN: Override for verifyCombine. Blocks harvesting when the thresher is off
--     (prevents collecting crop when only the cutter is running without the thresher).
--     AI is exempt from this check.
-- UA: Перевизначення verifyCombine. Блокує збирання врожаю коли молотарка вимкнена
--     (запобігає збору культури коли увімкнена лише жатка без молотарки).
--     AI звільнений від цієї перевірки.
function rhm_Combine:verifyCombine(superFunc, fruitType, outputFillType)
    local isAIActive = rhm_Combine.isAiWorkerActive(self)

    -- EN: Block crop intake only when thresher/feeder is 100% hard-jammed (state 3), simultaneously with full vehicle stop.
    --     Below 100%, the header continues cutting without leaving unharvested gaps on the field.
    -- UA: Блокуємо подачу маси лише при 100% повному клині (стан 3), одночасно з повною зупинкою комбайна.
    --     До 100% жатка продовжує косити без пропусків на полі.
    local spec_rhm = self.spec_rhm_Combine
    if spec_rhm then
        local halted = false
        if spec_rhm.cloggingSystem and spec_rhm.cloggingSystem.isIntakeHalted then
            halted = spec_rhm.cloggingSystem:isIntakeHalted()
        else
            local cState = (spec_rhm.data and spec_rhm.data.clogState) or 0
            local cLevel = (spec_rhm.data and spec_rhm.data.clogLevel) or 0
            halted = (cState == 3) or (cLevel >= 100.0)
        end
        if halted then
            return nil
        end
    end

    -- EN: Block harvesting if thresher is off.
    -- UA: Блокуємо збирання якщо молотарка вимкнена.
    if self.spec_turnOnVehicle ~= nil and not self:getIsTurnedOn() then
        if not isAIActive then
            return nil  -- Блокуємо харвестинг для гравця при вимкненій молотарці
        end
    end

    return superFunc(self, fruitType, outputFillType)
end
