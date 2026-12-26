-- EN: Central manager for the Realistic Harvesting mod. Created once per mission and stored
--     as the global g_realisticHarvestManager. Coordinates all mod subsystems:
--     settings, HUD, calibration GUI, console commands, and input events.
-- UA: Центральний менеджер мода Realistic Harvesting. Створюється один раз за місію і зберігається
--     як глобальний g_realisticHarvestManager. Координує всі підсистеми мода:
--     налаштування, HUD, GUI калібрування, консольні команди та події вводу.
RHM_RealisticHarvestManager = {}
RH_HarvestManager = RHM_RealisticHarvestManager
local RealisticHarvestManager_mt = Class(RHM_RealisticHarvestManager)

-- EN: Initializes all mod subsystems: settings, UI, HUD, calibration GUI, and console commands.
--     Creates the HUD and settings UI only on the game client (not dedicated server).
-- UA: Ініціалізує всі підсистеми мода: налаштування, UI, HUD, GUI калібрування і консольні команди.
--     Створює HUD і settings UI тільки на клієнті гри (не на виділеному сервері).
function RHM_RealisticHarvestManager.new(mission, modDirectory, modName)
    local self = setmetatable({}, RealisticHarvestManager_mt)

    self.mission = mission
    self.modDirectory = modDirectory
    self.modName = modName

    -- EN: Initialize settings: the RHMSettingsManager handles XML I/O, RHMSettings holds all values.
    -- UA: Ініціалізуємо налаштування: RHMSettingsManager обробляє XML, RHMSettings зберігає значення.
    self.settingsManager = RHMSettingsManager.new()
    self.settings = RHMSettings.new(self.settingsManager)

    -- EN: Expose public API through manager instance
    -- UA: Надаємо доступ до публічного API через екземпляр менеджера
    self.api = RHM_Api

    self.savedCameraRotatableInfo = {} -- EN: Stores camera rotatability before cursor mode / UA: Зберігає стан камери до режиму курсора
    self.clogClearHUD = RH_ClogClearHUD.new(self)

    -- EN: Multi-layer settings hooking to guarantee reliable injection into the game settings menu.
    -- UA: Багаторівневе підключення до налаштувань для надійної ін'єкції в меню гри.
    self:setupSettingsHooks()

    -- EN: Console commands are always registered (server and client need them).
    -- UA: Консольні команди реєструються завжди (і сервер, і клієнт їх потребують).
    self.settingsGUI = RHMSettingsGUI.new()
    self.settingsGUI:registerConsoleCommands()

    -- EN: Load saved settings from XML before creating HUD (HUD reads settings in its constructor).
    -- UA: Завантажуємо збережені налаштування з XML перед створенням HUD (HUD читає налаштування в конструкторі).
    self.settings:load()

    -- EN: Initialize server-authoritative harvest tracker for trip odometer and fleet history
    -- UA: Ініціалізуємо серверний трекер збору врожаю для одометра поля та історії техніки
    if RHM_HarvestTracker then
        self.harvestTracker = RHM_HarvestTracker.new()
    end

    -- EN: Initialize unified ground-truth field scanner (server active combine + client RH Map)
    -- UA: Ініціалізуємо єдиний сканер реальних меж та площі полів (сервер + карта RH клієнта)
    if RHM_FieldScanner then
        self.fieldScanner = RHM_FieldScanner.new()
    end

    -- EN: Initialize native 3-layer harvesting moisture simulation engine
    -- UA: Ініціалізуємо вбудовану 3-шарову систему симуляції вологості для жнив
    if RHM_MoistureSystem then
        self.moistureSystem = RHM_MoistureSystem.new()
    end

    -- EN: Initialize transport, storage & elevator crop quality grading manager
    -- UA: Ініціалізуємо менеджер якості партій у транспорті, сховищах та на елеваторі
    if RHM_GrainQualityManager then
        self.grainQualityManager = RHM_GrainQualityManager.new()
    end

    -- EN: Create the draggable HUD overlay (client only, handles display of live data).
    -- UA: Створюємо перетягуваний HUD (тільки клієнт, відображає живі дані).
    if mission:getIsClient() then
        if RHM_MoistureMap then
            self.moistureMap = RHM_MoistureMap.new()
        end

        if RHM_NotificationManager then
            self.notificationManager = RHM_NotificationManager.new(modDirectory, self.settings)
            RHM_NotificationManager.INSTANCE = self.notificationManager
        end

        self.hud = RHMDraggableHUD.new(self.modDirectory, self.settings)

        if not self.hud then
            Logging.error("RHM: Failed to create HUD instance!")
        end
    end

    -- EN: Create the visual calibration GUI (client only, for manual settings adjustment).
    -- UA: Створюємо візуальний GUI калібрування (тільки клієнт, для ручного регулювання).
    if mission:getIsClient() then
        self.clogClearHUD:initOverlay()
        self.calibrationGUI = RH_CombineTerminalController.new(modDirectory)
        self:registerGlobalActionEvents()
    end

    return self
end

-- EN: Toggles the calibration GUI open/closed for the given combine vehicle.
--     Validates that target vehicle belongs to the currently entered player vehicle hierarchy.
-- UA: Перемикає GUI калібрування відкритий/закритий для заданого комбайна.
--     Перевіряє, що цільовий транспорт належить до ієрархії поточної машини гравця.
function RHM_RealisticHarvestManager:toggleMenu(vehicle)
    if not self.calibrationGUI then return end

    local controlled = self:getControlledVehicle()
    if not controlled then return end

    -- Verify vehicle belongs to the current controlled vehicle hierarchy
    local target = vehicle
    local controlledRoot = (controlled.getRootVehicle and controlled:getRootVehicle()) or controlled.rootVehicle or controlled
    local targetRoot = target and ((target.getRootVehicle and target:getRootVehicle()) or target.rootVehicle or target)
    if not targetRoot or targetRoot ~= controlledRoot then
        target = controlled
    end

    self.calibrationGUI:toggle(target)
end

-- EN: Toggles interactive mouse cursor mode for HUD interaction and camera suspension.
-- UA: Перемикає режим інтерактивного курсора миші для взаємодії з HUD та призупинення камери.
function RHM_RealisticHarvestManager:toggleMouseCursor(vehicle)
    if not self.mission or not self.mission:getIsClient() then return end

    -- If calibration tablet is open, cursor is already active and managed by it
    if self.calibrationGUI and self.calibrationGUI.isOpen then
        return
    end

    local now = g_time or 0
    if self.lastCursorToggleTime and (now - self.lastCursorToggleTime) < 250 then
        return
    end
    self.lastCursorToggleTime = now

    local targetVehicle = vehicle or self:getControlledVehicle()
    self:setMouseCursorVisible(not self.isCursorVisible, targetVehicle)
end

-- EN: Sets cursor visibility state and freezes or restores vehicle camera rotation.
-- UA: Встановлює стан видимості курсора та заморожує або відновлює обертання камери.
function RHM_RealisticHarvestManager:setMouseCursorVisible(visible, vehicle)
    if not self.mission or not self.mission:getIsClient() then return end

    local targetVehicle = vehicle or self:getControlledVehicle()
    self.isCursorVisible = visible == true
    self.lastCursorToggleTime = g_time or 0

    if g_inputBinding and g_inputBinding.setShowMouseCursor then
        g_inputBinding:setShowMouseCursor(self.isCursorVisible)
    end

    local camTarget = targetVehicle
    if camTarget and camTarget.spec_enterable then
        RHMInputUtil.setCameraRotation(camTarget, not self.isCursorVisible, self.savedCameraRotatableInfo)
    end
end

-- EN: Shows the fullscreen Harvest History and Trip Telemetry GUI.
-- UA: Відкриває повноекранне меню історії збору врожаю та одометра поля.
function RHM_RealisticHarvestManager:showHarvestHistoryGUI(targetVehicle)
    if not self.harvestHistoryGUI then
        self:loadHarvestHistoryGUI()
    end
    if self.harvestHistoryGUI then
        self.harvestHistoryGUI.callerVehicle = targetVehicle
    end
    if g_gui then
        if g_gui.currentGui == nil then
            if self.calibrationGUI and self.calibrationGUI.isOpen then
                self.calibrationGUI:close()
            end
            g_gui:showGui("RHM_HarvestHistoryGUI")
        elseif g_gui.currentGuiName == "RHM_HarvestHistoryGUI" then
            g_gui:showGui("")
        end
    end
end

---EN: Registers global action events for the on-foot player context and general mission lifecycle.
---UA: Реєструє глобальні події дій для контексту пішого гравця та життєвого циклу місії.
function RHM_RealisticHarvestManager:registerGlobalActionEvents()
    if not (self.mission and self.mission:getIsClient()) then
        return
    end

    if not RHM_RealisticHarvestManager._globalActionEventsHooked then
        RHM_RealisticHarvestManager._globalActionEventsHooked = true

        -- Hook PlayerInputComponent for on-foot player context (FS25/FS22)
        if PlayerInputComponent and PlayerInputComponent.registerActionEvents then
            PlayerInputComponent.registerActionEvents = Utils.appendedFunction(
                PlayerInputComponent.registerActionEvents,
                function(inputComponent)
                    local mgr = g_realisticHarvestManager
                    if mgr == nil then return end
                    if not (inputComponent and inputComponent.player and inputComponent.player.isOwner) then
                        return
                    end
                    if not (g_inputBinding and InputAction and InputAction.RHM_OPEN_HARVEST_MENU) then
                        return
                    end

                    local contextName = PlayerInputComponent.INPUT_CONTEXT_NAME or "PLAYER"
                    g_inputBinding:beginActionEventsModification(contextName)
                    local _, eventId = g_inputBinding:registerActionEvent(
                        InputAction.RHM_OPEN_HARVEST_MENU,
                        mgr,
                        mgr.onGlobalActionOpenHarvestMenu,
                        false, -- triggerUp
                        true,  -- triggerDown
                        false, -- triggerAlways
                        true,  -- startActive
                        nil,
                        true
                    )
                    if eventId then
                        g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_NORMAL)
                        if g_i18n and g_i18n:hasText("input_RHM_OPEN_HARVEST_MENU") then
                            g_inputBinding:setActionEventText(eventId, g_i18n:getText("input_RHM_OPEN_HARVEST_MENU"))
                        end
                        g_inputBinding:setActionEventTextVisibility(eventId, true)
                    end
                    if InputAction.RHM_CLEAR_CLOG then
                        local _, clearEventId = g_inputBinding:registerActionEvent(
                            InputAction.RHM_CLEAR_CLOG,
                            mgr,
                            mgr.onGlobalActionClearClog,
                            true,  -- triggerUp
                            true,  -- triggerDown
                            false, -- triggerAlways
                            true,  -- startActive
                            nil,
                            true
                        )
                        if clearEventId then
                            mgr.clogClearHUD:setClearClogEventId(clearEventId)
                            g_inputBinding:setActionEventTextPriority(clearEventId, GS_PRIO_VERY_HIGH)
                            if g_i18n and g_i18n:hasText("input_RHM_CLEAR_CLOG") then
                                g_inputBinding:setActionEventText(clearEventId, g_i18n:getText("input_RHM_CLEAR_CLOG"))
                            end
                            g_inputBinding:setActionEventTextVisibility(clearEventId, false)
                        end
                    end
                    g_inputBinding:endActionEventsModification()
                end
            )
        end

        -- Hook FSBaseMission.registerActionEvents as an additional mission-level registration fallback
        if FSBaseMission and FSBaseMission.registerActionEvents then
            FSBaseMission.registerActionEvents = Utils.appendedFunction(
                FSBaseMission.registerActionEvents,
                function(mission)
                    local mgr = g_realisticHarvestManager
                    if mgr == nil then return end
                    if not (mission and mission:getIsClient()) then return end
                    if not (g_inputBinding and InputAction and InputAction.RHM_OPEN_HARVEST_MENU) then
                        return
                    end
                    local _, eventId = g_inputBinding:registerActionEvent(
                        InputAction.RHM_OPEN_HARVEST_MENU,
                        mgr,
                        mgr.onGlobalActionOpenHarvestMenu,
                        false,
                        true,
                        false,
                        true,
                        nil,
                        true
                    )
                    if eventId then
                        g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_NORMAL)
                        if g_i18n and g_i18n:hasText("input_RHM_OPEN_HARVEST_MENU") then
                            g_inputBinding:setActionEventText(eventId, g_i18n:getText("input_RHM_OPEN_HARVEST_MENU"))
                        end
                        g_inputBinding:setActionEventTextVisibility(eventId, true)
                    end
                end
            )
        end

        -- Ensure non-combine vehicle hooks (Enterable, Drivable, Vehicle) are applied
        if rhm_Combine and rhm_Combine.applyGlobalVehicleHooks then
            rhm_Combine.applyGlobalVehicleHooks()
        end
    end

    -- If player is already active on foot during post-load, ensure immediate binding
    local lp = g_localPlayer or (g_currentMission and g_currentMission.player)
    if lp and lp.isOwner and g_inputBinding and InputAction and InputAction.RHM_OPEN_HARVEST_MENU then
        local contextName = (PlayerInputComponent and PlayerInputComponent.INPUT_CONTEXT_NAME) or "PLAYER"
        g_inputBinding:beginActionEventsModification(contextName)
        local _, eventId = g_inputBinding:registerActionEvent(
            InputAction.RHM_OPEN_HARVEST_MENU,
            self,
            self.onGlobalActionOpenHarvestMenu,
            false,
            true,
            false,
            true,
            nil,
            true
        )
        if eventId then
            g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_NORMAL)
            if g_i18n and g_i18n:hasText("input_RHM_OPEN_HARVEST_MENU") then
                g_inputBinding:setActionEventText(eventId, g_i18n:getText("input_RHM_OPEN_HARVEST_MENU"))
            end
            g_inputBinding:setActionEventTextVisibility(eventId, true)
        end
        g_inputBinding:endActionEventsModification()
    end
end

---EN: Action event callback triggered when pressing Shift+J outside of a combine vehicle.
---UA: Зворотний виклик події дії при натисканні Shift+J поза комбайном.
function RHM_RealisticHarvestManager:onGlobalActionOpenHarvestMenu(actionName, inputValue, callbackState, isAnalog)
    local mgr = self
    if not (mgr and mgr.showHarvestHistoryGUI) then
        mgr = g_realisticHarvestManager
    end
    if mgr and mgr.showHarvestHistoryGUI then
        mgr:showHarvestHistoryGUI(nil)
    end
end

-- EN: Loads GUI profiles and XML frames for the native TabbedMenu harvest history dialog.
-- UA: Завантажує профілі та XML-фрейми для нативного діалогу журналу врожаю (TabbedMenu).
function RHM_RealisticHarvestManager:loadHarvestHistoryGUI()
    if not (g_gui and self.mission and self.mission:getIsClient()) then return end

    g_gui:loadProfiles(self.modDirectory .. "src/ui/history/guiProfiles.xml")

    local tripFrame = RHM_HarvestHistoryTrip.new(g_i18n)
    g_gui:loadGui(self.modDirectory .. "src/ui/history/frames/RH_HarvestHistoryTrip.xml", "RHM_HarvestHistoryTrip", tripFrame, true)

    local fieldsFrame = RHM_HarvestHistoryFields.new(g_i18n)
    g_gui:loadGui(self.modDirectory .. "src/ui/history/frames/RH_HarvestHistoryFields.xml", "RHM_HarvestHistoryFields", fieldsFrame, true)

    local fleetFrame = RHM_HarvestHistoryFleet.new(g_i18n)
    g_gui:loadGui(self.modDirectory .. "src/ui/history/frames/RH_HarvestHistoryFleet.xml", "RHM_HarvestHistoryFleet", fleetFrame, true)

    local analyticsFrame = RHM_HarvestHistoryAnalytics.new(g_i18n)
    g_gui:loadGui(self.modDirectory .. "src/ui/history/frames/RH_HarvestHistoryAnalytics.xml", "RHM_HarvestHistoryAnalytics", analyticsFrame, true)

    local moistureMapFrame = RHM_HarvestHistoryMoistureMap.new(g_i18n)
    g_gui:loadGui(self.modDirectory .. "src/ui/history/frames/RH_HarvestHistoryMoistureMap.xml", "RHM_HarvestHistoryMoistureMap", moistureMapFrame, true)

    self.harvestHistoryGUI = RHM_HarvestHistoryGUI.new(g_messageCenter, g_i18n, g_inputBinding)
    g_gui:loadGui(self.modDirectory .. "src/ui/history/RH_HarvestHistoryGUI.xml", "RHM_HarvestHistoryGUI", self.harvestHistoryGUI)
end

-- EN: Toggles the small telemetry HUD overlay visibility and saves setting.
-- UA: Перемикає видимість малого телеметричного HUD та зберігає налаштування.
function RHM_RealisticHarvestManager:toggleHUD()
    if not self.settings then return end
    self.settings.showHUD = not self.settings.showHUD
    if self.settings.save then
        self.settings:save()
    end
    local stateStr = self.settings.showHUD and "ON" or "OFF"
    if g_i18n then
        if self.settings.showHUD and g_i18n:hasText("ui_on") then
            stateStr = g_i18n:getText("ui_on")
        elseif not self.settings.showHUD and g_i18n:hasText("ui_off") then
            stateStr = g_i18n:getText("ui_off")
        end
    end
    local msg = string.format("RHM HUD: %s", stateStr)
    if g_currentMission and g_currentMission.showBlinkingWarning then
        g_currentMission:showBlinkingWarning(msg, 2000)
    end
end

---EN: Sets up class-level hooks on InGameMenu and InGameMenuSettingsFrame to inject RHM settings.
---    Avoids shadowing pageSettings.onFrameOpen on the instance so external settings UIs remain compatible.
---UA: Налаштовує хуки рівня класу для InGameMenu та InGameMenuSettingsFrame для ін'єкції налаштувань RHM.
---    Не перезаписує pageSettings.onFrameOpen на екземплярі, зберігаючи сумісність із зовнішніми меню налаштувань.
function RHM_RealisticHarvestManager:setupSettingsHooks()
    if not (self.mission and self.mission:getIsClient() and g_gui) then
        return
    end

    local function ensureAdditionalGameSettings()
        if g_additionalSettingsManager and g_additionalSettingsManager.settingsPage then
            if g_additionalSettingsManager.settingsPage.updateAlternating then
                g_additionalSettingsManager.settingsPage:updateAlternating()
            end
        end
    end

    -- 1. Hook InGameMenu.onMenuOpened (Global class-level hook, completely immune to pageSettings shadowing & rejoin stacking)
    if InGameMenu and InGameMenu.onMenuOpened and not RHM_RealisticHarvestManager._inGameMenuOpenedHooked then
        InGameMenu.onMenuOpened = Utils.appendedFunction(
            InGameMenu.onMenuOpened,
            function()
                local mgr = g_realisticHarvestManager
                if mgr and mgr.settings then
                    RHMSettingsUI.inject(mgr.settings)
                    RHMSettingsUI.refreshUI(mgr.settings)
                    ensureAdditionalGameSettings()
                end
            end
        )
        RHM_RealisticHarvestManager._inGameMenuOpenedHooked = true
    end

    -- 2. Hook InGameMenuSettingsFrame.onFrameOpen (Class-level hook)
    if InGameMenuSettingsFrame and InGameMenuSettingsFrame.onFrameOpen and not RHM_RealisticHarvestManager._settingsFrameClassHooked then
        InGameMenuSettingsFrame.onFrameOpen = Utils.prependedFunction(
            InGameMenuSettingsFrame.onFrameOpen,
            function()
                local mgr = g_realisticHarvestManager
                if mgr and mgr.settings then
                    RHMSettingsUI.inject(mgr.settings)
                    RHMSettingsUI.refreshUI(mgr.settings)
                    ensureAdditionalGameSettings()
                end
            end
        )
        RHM_RealisticHarvestManager._settingsFrameClassHooked = true
    end
end

-- EN: Called after the mission finishes loading. Initializes HUD overlay assets (textures, positions).
-- UA: Викликається після завершення завантаження місії. Ініціалізує ресурси HUD (текстури, позиції).
function RHM_RealisticHarvestManager:onMissionLoaded()
    self:setupSettingsHooks()
    if self.mission:getIsServer() and self.harvestTracker then
        self.harvestTracker:onVehiclesChanged()
        g_messageCenter:subscribe(MessageType.VEHICLE_REMOVED, self.harvestTracker.onVehiclesChanged, self.harvestTracker)
    end

    if self.mission and self.mission:getIsClient() then
        RHMSettingsUI.inject(self.settings)
        RHMSettingsUI.refreshUI(self.settings)
    end

    if self.notificationManager then
        self.notificationManager:load()
    end
    if self.hud then
        self.hud:load()
    end

    if self.mission and self.mission:getIsClient() then
        self:loadHarvestHistoryGUI()
        self:registerGlobalActionEvents()
    end
end

-- EN: Resolves the active combine vehicle using canonical RHM_Api traversal.
-- UA: Знаходить активний комбайн через канонічний обхід RHM_Api.
local function findCombineInHierarchy(vehicle)
    if RHM_Api and RHM_Api.findCombine then
        return RHM_Api.findCombine(vehicle)
    end
    return vehicle
end

-- EN: Returns the vehicle currently controlled by the local player.
--     Falls back through multiple methods to handle various FS25 versions/states.
-- UA: Повертає транспортний засіб, яким зараз керує локальний гравець.
--     Перебирає кілька методів для підтримки різних версій/станів FS25.
function RHM_RealisticHarvestManager:getControlledVehicle()
    if g_localPlayer and g_localPlayer.getCurrentVehicle then
        local v = g_localPlayer:getCurrentVehicle()
        if v then return v end
    end
    if g_currentMission then
        if g_currentMission.getControlledVehicle then
            local v = g_currentMission:getControlledVehicle()
            if v then return v end
        end
        if g_currentMission.controlledVehicle then
            return g_currentMission.controlledVehicle
        end
        if g_currentMission.player and g_currentMission.player.getCurrentVehicle then
            local v = g_currentMission.player:getCurrentVehicle()
            if v then return v end
        end
    end
    return nil
end

-- EN: Called every game frame. Updates the calibration GUI and HUD data.
--     Searches the player's vehicle hierarchy for a combine spec to track live data.
--     Only updates HUD when a combine is found and running.
-- UA: Викликається щоразу за кадр гри. Оновлює GUI калібрування і дані HUD.
--     Шукає в ієрархії транспорту гравця специфікацію комбайна для відстеження живих даних.
--     Оновлює HUD тільки коли знайдено і запущено комбайн.
local function showWarningModal(l10nKey, fallbackText, extraDetails)
    local warnText = (g_i18n and l10nKey and g_i18n:hasText(l10nKey))
        and g_i18n:getText(l10nKey)
        or fallbackText
    if type(extraDetails) == "string" and extraDetails ~= "" then
        warnText = warnText .. "\n\n" .. extraDetails
    end
    if InfoDialog ~= nil and type(InfoDialog.show) == "function" then
        InfoDialog.show(warnText, nil, nil, DialogElement and DialogElement.TYPE_WARNING or nil)
    elseif g_gui ~= nil and type(g_gui.showInfoDialog) == "function" then
        g_gui:showInfoDialog({
            text = warnText,
            dialogType = DialogElement and DialogElement.TYPE_WARNING or nil,
            isCloseAllowed = true
        })
    end
end

function RHM_RealisticHarvestManager:update(dt)
    if self.moistureSystem and self.moistureSystem.update then
        local diag = RHM_DiagnosticTool
        if diag and diag.isPerfEnabled == true and getTimeSec ~= nil then
            local t0 = getTimeSec()
            self.moistureSystem:update(dt)
            diag.perfSample("moistureSys", (getTimeSec() - t0) * 1000.0)
        else
            self.moistureSystem:update(dt)
        end
    end
    if self.grainQualityManager and self.grainQualityManager.update then
        self.grainQualityManager:update(dt)
    end
    if self.fieldScanner and self.fieldScanner.update then
        self.fieldScanner:update(dt)
    end
    if self.moistureMap and self.moistureMap.update then
        self.moistureMap:update(dt)
    end

    -- EN: Detect unofficial external runtime patches and mutually exclusive combine physics controllers
    -- UA: Виявляємо сторонні модифікації внутрішніх функцій у рантаймі та конфліктуючі контролери фізики комбайна
    if RHM_ModCompatibility and (not self._integrityWarned or not self._conflictWarned) then
        self._integrityCheckTimer = (self._integrityCheckTimer or 0) + (dt or 0)
        self._integrityCheckStage = self._integrityCheckStage or 0
        local shouldProbe = false
        local isInitialStage = false
        if self._integrityCheckStage == 0 and self._integrityCheckTimer >= 3500 then
            self._integrityCheckStage = 1
            shouldProbe = true
            isInitialStage = true
        elseif self._integrityCheckStage == 1 and self._integrityCheckTimer >= 12000 then
            self._integrityCheckStage = 2
            shouldProbe = true
        end

        if shouldProbe then
            if not self._integrityWarned and RHM_ModCompatibility.checkRuntimeIntegrity then
                local isTampered, tamperedList, culpritList = RHM_ModCompatibility.checkRuntimeIntegrity()
                if isTampered and tamperedList then
                    self._integrityTamperedList = tamperedList
                    self._integrityCulprits = culpritList
                    if not self._integrityLogged then
                        self._integrityLogged = true
                        local culpritSummary = (culpritList ~= nil and #culpritList > 0)
                            and table.concat(culpritList, ", ")
                            or "unresolved (wrapped override)"
                        Logging.warning(
                            "RHM [Integrity]: External script modified internal RHM function(s): %s | Detected mod(s): %s. "
                                .. "Unofficial overrides may cause inaccurate load, speed limiting, or crop losses.",
                            table.concat(tamperedList, ", "),
                            culpritSummary
                        )
                    end
                    if self.mission and self.mission:getIsClient() then
                        self._integrityPendingModal = true
                    else
                        self._integrityWarned = true
                    end
                end
            end

            if isInitialStage and not self._conflictWarned and RHM_ModCompatibility.checkConflictingCombineMods then
                local hasConflict, conflictModName = RHM_ModCompatibility.checkConflictingCombineMods()
                if hasConflict then
                    local conflictLabel = (RHM_ModCompatibility.formatModLabel and RHM_ModCompatibility.formatModLabel(conflictModName))
                        or tostring(conflictModName)
                    self._conflictModLabel = conflictLabel
                    if not self._conflictLogged then
                        self._conflictLogged = true
                        Logging.warning(
                            "RHM [Compatibility]: Conflicting combine physics controller detected (%s). "
                                .. "Running multiple combine load/speed controllers simultaneously may cause erratic speed limits or inaccurate telemetry. "
                                .. "Please keep only one enabled in this savegame.",
                            conflictLabel
                        )
                    end
                    if self.mission and self.mission:getIsClient() then
                        self._conflictPendingModal = true
                    else
                        self._conflictWarned = true
                    end
                end
            end
        end

        if self.mission and self.mission:getIsClient() and (self._integrityPendingModal or self._conflictPendingModal) then
            local isGuiVisible = g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible()
            if not isGuiVisible then
                if self._integrityPendingModal then
                    self._integrityPendingModal = false
                    self._integrityWarned = true
                    local details = nil
                    if self._integrityCulprits ~= nil and #self._integrityCulprits > 0 then
                        local fmt = (g_i18n and g_i18n:hasText("rhm_warn_detected_mod") and g_i18n:getText("rhm_warn_detected_mod"))
                            or "Detected mod(s): %s"
                        details = string.format(fmt, table.concat(self._integrityCulprits, ", "))
                    elseif self._integrityTamperedList ~= nil and #self._integrityTamperedList > 0 then
                        local fmt = (g_i18n and g_i18n:hasText("rhm_warn_modified_functions") and g_i18n:getText("rhm_warn_modified_functions"))
                            or "Modified function(s): %s"
                        details = string.format(fmt, table.concat(self._integrityTamperedList, ", "))
                    end
                    showWarningModal(
                        "rhm_warn_external_physics_override",
                        "Warning: An external mod has modified internal Realistic Harvesting physics functions outside the official API. "
                            .. "This may cause inaccurate engine load, stuck speed limits, or incorrect crop losses. "
                            .. "Please disable unofficial third-party addons that patch this mod.",
                        details
                    )
                elseif self._conflictPendingModal then
                    self._conflictPendingModal = false
                    self._conflictWarned = true
                    local conflictDetails = nil
                    if self._conflictModLabel ~= nil and self._conflictModLabel ~= "" then
                        local fmt = (g_i18n and g_i18n:hasText("rhm_warn_detected_mod") and g_i18n:getText("rhm_warn_detected_mod"))
                            or "Detected mod(s): %s"
                        conflictDetails = string.format(fmt, self._conflictModLabel)
                    end
                    showWarningModal(
                        "rhm_warn_conflicting_combine_mod",
                        "Warning: Another combine realism or speed/load controller mod is loaded alongside Realistic Harvesting. "
                            .. "Running two combine physics controllers at the same time may cause conflicting speed limits, engine loads, and crop losses. "
                            .. "Please keep only one enabled in this savegame.",
                        conflictDetails
                    )
                end
            end
        end
    end

    -- EN: Server-side tracker ticks to broadcast stats to clients
    -- UA: Серверний трекер оновлює стан та транслює статистику клієнтам
    if self.harvestTracker then
        local diag = RHM_DiagnosticTool
        if diag and diag.isPerfEnabled == true and getTimeSec ~= nil then
            local t0 = getTimeSec()
            self.harvestTracker:update(dt)
            diag.perfSample("trackerUpdate", (getTimeSec() - t0) * 1000.0)
        else
            self.harvestTracker:update(dt)
        end
    end

    -- EN: Dedicated servers have no local client, HUD or UI. Skip client updates.
    -- UA: Виділені сервери не мають локального клієнта, HUD або UI. Пропускаємо клієнтські оновлення.
    if not self.mission:getIsClient() then
        return
    end

    -- EN: If any game GUI (ESC pause menu, shop, map) is open, cleanly close our calibration GUI
    -- UA: Якщо відкритий будь-який GUI гри (меню паузи ESC, магазин, карта), чисто закриваємо GUI калібрування
    if g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible() then
        if self.calibrationGUI and self.calibrationGUI.isOpen then
            self.calibrationGUI:close()
        end
        if self.isCursorVisible then
            self:setMouseCursorVisible(false)
        end
        return
    end

    local controlledVehicle = self:getControlledVehicle()
    if self.lastControlledVehicle ~= nil and self.lastControlledVehicle ~= controlledVehicle then
        if self.calibrationGUI and self.calibrationGUI.isOpen then
            self.calibrationGUI:close()
        end
        if self.isCursorVisible then
            self:setMouseCursorVisible(false, self.lastControlledVehicle)
        end
    end
    self.lastControlledVehicle = controlledVehicle

    if self.calibrationGUI then
        self.calibrationGUI:update(dt)
    end

    if self.hud then
        local vehicle = controlledVehicle
        local combineVehicle = nil

        if vehicle then
            -- EN: For modular systems (Nexat), search from the root vehicle of the train.
            -- UA: Для модульних систем (Nexat), шукаємо від кореневого транспортного засобу.
            local searchRoot = vehicle.rootVehicle or vehicle
            local now = g_time
            local throttleMs = 250

            -- EN: Cache optimization: only search hierarchy if vehicle changed or timeout expired (works for both combines and non-combines)
            -- UA: Оптимізація кешу: шукаємо ієрархію тільки якщо транспорт змінився або таймаут минув (працює як для комбайнів, так і для не-комбайнів)
            if vehicle == self._rhmHudVehicleRef and searchRoot == self._rhmHudSearchRootRef
                and (now - (self._rhmHudHierarchySearchTime or 0)) < throttleMs then
                combineVehicle = self.lastActiveCombine
            else
                combineVehicle = findCombineInHierarchy(searchRoot)
                self._rhmHudHierarchySearchTime = now
                self._rhmHudVehicleRef = vehicle
                self._rhmHudSearchRootRef = searchRoot
            end
        else
            -- EN: Clear cache when no vehicle controlled
            -- UA: Очищаємо кеш коли немає контрольованого транспорту
            self._rhmHudVehicleRef = nil
            self._rhmHudSearchRootRef = nil
        end

        self.lastActiveCombine = combineVehicle

        if combineVehicle then
            self.hud:setVehicle(combineVehicle)
            self.hud:update(dt)
        else
            self.hud:setVehicle(nil)
        end
    end

    if self.notificationManager then
        self.notificationManager:update(dt, self.lastActiveCombine)
    end

    -- EN: On-foot proximity check & manual blockage clearing handler (Realistic Clogging Mode)
    -- UA: Перевірка відстані пішки та обробник ручного прочищення забитого комбайна
    if controlledVehicle == nil and self.settings and self.settings.cloggingMode == 3 then
        self:updateOnFootClogClearing(dt)
    else
        self.clogClearHUD:resetOnFootState()
    end
end

function RHM_RealisticHarvestManager:onGlobalActionClearClog(actionName, inputValue, callbackState, isAnalog)
    self.clogClearHUD:onGlobalActionClearClog(actionName, inputValue, callbackState, isAnalog)
end

function RHM_RealisticHarvestManager:setCombineBlocked(vehicle, isBlocked)
    self.clogClearHUD:setCombineBlocked(vehicle, isBlocked)
end

function RHM_RealisticHarvestManager:updateOnFootClogClearing(dt)
    self.clogClearHUD:updateOnFootClogClearing(dt)
end

function RHM_RealisticHarvestManager:drawManualClearIndicator(combine)
    self.clogClearHUD:drawManualClearIndicator(combine)
end

function RHM_RealisticHarvestManager:drawCabReverseIndicator(combine)
    self.clogClearHUD:drawCabReverseIndicator(combine)
end

-- EN: Draws the telemetry HUD inside the base game HUD layer so external vehicle HUDs and dropdowns render on top.
-- UA: Малює телеметричний HUD на базовому шарі HUD гри, щоб зовнішні HUD та випадаючі списки рендерилися поверх нього.
function RHM_RealisticHarvestManager:drawHUDLayer()
    if not (self.mission and self.mission:getIsClient()) then
        return
    end
    if not (self.hud and self.lastActiveCombine and self.settings and self.settings.showHUD) then
        return
    end
    if self.hud.isDragging then
        return
    end
    local playerVehicle = self.lastControlledVehicle or self:getControlledVehicle()
    if not playerVehicle then
        return
    end
    local diag = RHM_DiagnosticTool
    if diag and diag.isPerfEnabled == true and getTimeSec ~= nil then
        local t0 = getTimeSec()
        self.hud:draw()
        diag.perfSample("hudDraw", (getTimeSec() - t0) * 1000.0)
    else
        self.hud:draw()
    end
    self._hudLayerDrawn = true
end

-- EN: Called every game frame to draw the HUD and calibration GUI.
--     Suppresses all drawing when any game menu is open, when the game HUD is hidden,
--     or when the player is not in a vehicle.
-- UA: Викликається щоразу за кадр для відображення HUD і GUI калібрування.
--     Пригнічує всі малювання коли відкрите будь-яке меню гри, коли HUD гри прихований,
--     або коли гравець не в транспортному засобі.
function RHM_RealisticHarvestManager:draw()
    local hudLayerDrawn = (self._hudLayerDrawn == true)
    self._hudLayerDrawn = false

    if not self.mission:getIsClient() then
        return
    end

    -- EN: Skip all drawing when any FS25 GUI screen is visible (e.g. ESC menu, map, settings).
    -- UA: Пропускаємо все малювання коли відкритий будь-який GUI екран FS25 (меню ESC, карта, налаштування).
    if g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible() then
        return
    end

    -- EN: Calibration GUI is drawn above the HUD independently.
    -- UA: GUI калібрування малюється поверх HUD незалежно.
    if self.calibrationGUI then
        self.calibrationGUI:draw()
    end

    -- EN: Respect third-party HUD hider mods by checking game HUD visibility.
    -- UA: Поважаємо сторонні моди приховування HUD, перевіряючи видимість HUD гри.
    if g_currentMission and g_currentMission.hud and g_currentMission.hud.getIsVisible and not g_currentMission.hud:getIsVisible() then
        return
    end

    -- EN: Notification and tutorial panel drawn independently over HUD
    -- UA: Панель сповіщень та підказок малюється незалежно поверх HUD
    if self.notificationManager then
        self.notificationManager:draw()
    end

    -- EN: Render on-foot manual blockage clearing prompt & cab reverse indicator
    -- UA: Малюємо підказку та шкалу ручного прочищення та індикатор реверсу у кабіні
    local combineVehicle = self.lastActiveCombine
    if self.clogClearHUD then
        self.clogClearHUD:draw(combineVehicle)
    end
    if not (self.hud and combineVehicle) then
        return
    end

    -- EN: Don't draw HUD if the player has exited the vehicle. Reuses cached vehicle from update() to avoid duplicate API calls.
    -- UA: Не малюємо HUD якщо гравець вийшов з транспортного засобу. Перевикористовує кеш з update() без повторних викликів API.
    local playerVehicle = self.lastControlledVehicle or self:getControlledVehicle()
    if not playerVehicle then
        return
    end

    -- Draw on top only while actively dragging or if base HUD layer did not run this frame
    if self.settings and self.settings.showHUD then
        if self.hud.isDragging or not hudLayerDrawn then
            self.hud:draw()
        end
    end
end

-- EN: Cleans up all HUD and GUI resources on mission end.
-- UA: Очищає всі ресурси HUD і GUI при завершенні місії.
function RHM_RealisticHarvestManager:delete()
    if self.clogClearHUD then
        self.clogClearHUD:delete()
        self.clogClearHUD = nil
    end
    if RHMSettingsUI and RHMSettingsUI.onMissionUnload then
        RHMSettingsUI.onMissionUnload()
    end
    if self.harvestTracker then g_messageCenter:unsubscribeAll(self.harvestTracker) end
    if self.fieldScanner then
        self.fieldScanner:delete()
        self.fieldScanner = nil
    end
    if self.moistureMap then
        self.moistureMap:delete()
        self.moistureMap = nil
    end
    if self.grainQualityManager then
        self.grainQualityManager:delete()
        self.grainQualityManager = nil
    end
    if self.moistureSystem then
        self.moistureSystem:delete()
        self.moistureSystem = nil
    end
    if self.notificationManager then
        self.notificationManager:delete()
        self.notificationManager = nil
        RHM_NotificationManager.INSTANCE = nil
    end
    if self.hud then
        self.hud:delete()
        self.hud = nil
    end
    if self.settingsGUI and self.settingsGUI.unregisterConsoleCommands then
        self.settingsGUI:unregisterConsoleCommands()
    end
    if self.calibrationGUI then
        self.calibrationGUI:delete()
        self.calibrationGUI = nil
    end
end

-- EN: Routes mouse events to the calibration GUI first, then to the HUD (for dragging).
--     The GUI gets priority so it can capture events before the HUD.
-- UA: Направляє події миші спочатку до GUI калібрування, а потім до HUD (для перетягування).
--     GUI отримує пріоритет, щоб перехоплювати події до HUD.
function RHM_RealisticHarvestManager:mouseEvent(posX, posY, isDown, isUp, button)
    if not self.mission:getIsClient() then
        return false
    end

    if g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible() then
        return false
    end

    if self.notificationManager and self.notificationManager:mouseEvent(posX, posY, isDown, isUp, button) then
        return true
    end

    if self.calibrationGUI and self.calibrationGUI:mouseEvent(posX, posY, isDown, isUp, button) then
        return true
    end

    local controlled = self.lastControlledVehicle or self:getControlledVehicle()
    if self.hud then
        if self.lastActiveCombine and controlled then
            if self.hud:mouseEvent(posX, posY, isDown, isUp, button) then
                return true
            end
        elseif self.hud.isDragging then
            self.hud.isDragging = false
            self.hud.hasMoved = false
            self.hud.isNearDock = false
        end
    end

    -- EN: When standalone cursor mode is active:
    --     Toggle off on Middle Mouse Button (MMB / button 3).
    --     Do NOT capture or interfere with Right Mouse Button (RMB / button 2) to preserve clean compatibility with auxiliary menus and vehicle controls.
    -- UA: Коли автономний курсор активний:
    --     Вимикаємо на клік коліщатка (MMB / button 3).
    --     НЕ перехоплюємо та не чіпаємо ПКМ (RMB / button 2), щоб зберегти повну сумісність із зовнішніми меню та керуванням техніки.
    if self.isCursorVisible then
        local isMMB = (button == 3) or (Input and button == Input.MOUSE_BUTTON_MIDDLE)
        if isDown and isMMB then
            self:toggleMouseCursor()
            return true
        end

        local isLMB = (button == 1) or (Input and button == Input.MOUSE_BUTTON_LEFT)
        if isLMB and (isDown or isUp) then
            if RHM_ModCompatibility and RHM_ModCompatibility.isExternalHudBlockingMouse
                and RHM_ModCompatibility.isExternalHudBlockingMouse(posX, posY, self.lastActiveCombine or controlled) then
                return false
            end
            -- Consume LMB outside HUD so in-cab clicks don't trigger vehicle implements while cursor mode is active
            return true
        end
    end

    return false
end

function RHM_RealisticHarvestManager:shouldSuppressPauseMenu()
    local now = g_time or 0
    if self._escBlockActive == true then
        if now <= (self._escConsumedUntilMs or 0) then
            return true
        end
        self._escBlockActive = false
    end
    if now <= (self._escConsumedUntilMs or 0) then
        return true
    end
    if g_gui == nil or not g_gui:getIsGuiVisible() then
        local calGui = self.calibrationGUI
        if calGui and calGui.isOpen then
            if calGui.isSaveModalOpen and calGui.closeSaveProfileModal then
                calGui:closeSaveProfileModal()
            else
                calGui:close()
            end
            self._escConsumedUntilMs = now + 200
            return true
        end
        if self.isCursorVisible then
            self:setMouseCursorVisible(false)
            self._escConsumedUntilMs = now + 200
            return true
        end
    end
    return false
end

-- EN: Key event handler. Allows pressing ESC to cleanly close calibration GUI.
-- UA: Обробник подій клавіатури. Дозволяє клавішею ESC чисто закривати GUI калібрування.
function RHM_RealisticHarvestManager:keyEvent(unicode, sym, modifier, isDown)
    if sym == Input.KEY_esc and not isDown and self._escBlockActive == true then
        self._escBlockActive = false
        self._escConsumedUntilMs = (g_time or 0) + 120
        return true
    end

    if self.calibrationGUI and self.calibrationGUI.isOpen and self.calibrationGUI.isSaveModalOpen and self.calibrationGUI.keyEvent then
        if self.calibrationGUI:keyEvent(unicode, sym, modifier, isDown) then
            if isDown and sym == Input.KEY_esc then
                self._escBlockActive = true
                self._escConsumedUntilMs = (g_time or 0) + 2000
            end
            return true
        end
    end

    if isDown and self.notificationManager and self.notificationManager:keyEvent(unicode, sym, modifier, isDown) then
        return true
    end

    if isDown and sym == Input.KEY_esc then
        if self.calibrationGUI and self.calibrationGUI.isOpen then
            self.calibrationGUI:close()
            self._escBlockActive = true
            self._escConsumedUntilMs = (g_time or 0) + 2000
            return true
        end
        if self.isCursorVisible then
            self:setMouseCursorVisible(false)
            self._escBlockActive = true
            self._escConsumedUntilMs = (g_time or 0) + 2000
            return true
        end
    end
    return false
end

-- ============================================================================
-- EN: PUBLIC API FOR THIRD-PARTY MODS (DELEGATED TO RHM_Api)
-- UA: ПУБЛІЧНИЙ API ДЛЯ СТОРОННІХ МОДІВ (ДЕЛЕГУЄТЬСЯ ДО RHM_Api)
-- ============================================================================

---EN: Returns current feed-rate engine load (0 to 100+ %) for a given vehicle or active combine.
---UA: Повертає поточне навантаження двигуна від збирання (0 до 100+ %) для вказаного або активного комбайна.
---@param vehicle table|nil Optional vehicle object. If nil, uses currently controlled vehicle.
---@return number engineLoad Current load percentage (0.0 if not harvesting or not an RHM combine).
function RHM_RealisticHarvestManager:getEngineLoad(vehicle)
    if RHM_Api and RHM_Api.getEngineLoad then
        return RHM_Api.getEngineLoad(vehicle)
    end
    local target = vehicle or self:getControlledVehicle()
    if not target then return 0.0 end
    local combine = findCombineInHierarchy(target.rootVehicle or target)
    if combine and combine.spec_rhm_Combine and combine.spec_rhm_Combine.loadCalculator then
        return combine.spec_rhm_Combine.loadCalculator:getEngineLoad() or 0.0
    end
    return 0.0
end

---EN: Returns normalized engine load factor strictly clamped between 0.0 and 1.0 (for telemetry and wear integration).
---UA: Повертає нормалізоване навантаження двигуна від 0.0 до 1.0 (для інтеграції телеметрії та зносу).
---@param vehicle table|nil
---@return number normalizedLoad (0.0 .. 1.0)
function RHM_RealisticHarvestManager:getNormalizedEngineLoad(vehicle)
    if RHM_Api and RHM_Api.getNormalizedEngineLoad then
        return RHM_Api.getNormalizedEngineLoad(vehicle)
    end
    local raw = self:getEngineLoad(vehicle)
    return math.max(0.0, math.min(1.0, raw / 100.0))
end

---EN: Checks if a vehicle is an active combine managed by Realistic Harvesting.
---UA: Перевіряє чи є транспорт активним комбайном під керуванням Realistic Harvesting.
---@param vehicle table|nil
---@return boolean
function RHM_RealisticHarvestManager:isRHMActive(vehicle)
    if RHM_Api and RHM_Api.isRHMActive then
        return RHM_Api.isRHMActive(vehicle)
    end
    local target = vehicle or self:getControlledVehicle()
    if not target then return false end
    local combine = findCombineInHierarchy(target.rootVehicle or target)
    return (combine ~= nil and combine.spec_rhm_Combine ~= nil)
end

---EN: Returns live telemetry data table (load, moisture, cropLoss, tonPerHour, yield, etc.).
---UA: Повертає таблицю живої телеметрії (навантаження, вологість, втрати, продуктивність, врожайність тощо).
---@param vehicle table|nil
---@return table|nil
function RHM_RealisticHarvestManager:getVehicleData(vehicle)
    if RHM_Api and RHM_Api.getTelemetry then
        return RHM_Api.getTelemetry(vehicle)
    end
    local target = vehicle or self:getControlledVehicle()
    if not target then return nil end
    local combine = findCombineInHierarchy(target.rootVehicle or target)
    if combine and combine.spec_rhm_Combine then
        return combine.spec_rhm_Combine.data
    end
    return nil
end
