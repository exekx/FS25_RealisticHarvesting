-- EN: Input action registration, external button-box bindings, modular carrier hooks, and cab camera callbacks.
-- UA: Реєстрація дій вводу, зовнішні бінди, хуки модульних носіїв та колбеки камери кабіни.

RH_Combine = RH_Combine or {}

-- EN: Global hook for non-combine vehicles in a modular system (e.g. NEXAT main tractor).
--     The standard RH_Combine:onRegisterActionEvents only fires for vehicles that have spec_rh_Combine.
--     For NEXAT, the player drives the main tractor which doesn't. We solve this by hooking
--     Vehicle.onRegisterActionEvents globally: if the vehicle doesn't have our spec but IS in
--     a hierarchy that contains one, we still register RH_OPEN_MENU on it.
-- UA: Глобальний хук для транспортних засобів шо не є комбайнами в модульній системі (напр. головний трактор NEXAT).
--     Стандартний RH_Combine:onRegisterActionEvents викликається лише для засобів з spec_rh_Combine.
--     Для NEXAT гравець керує трактором який цього не має. Ми вирішуємо це хуком
--     глобального Vehicle.onRegisterActionEvents: якщо засіб не має нашої спец, але IE в ієрархії з нею, ми все одно реєструємо RH_OPEN_MENU.

local RH_EXTERNAL_CONTROL_ACTIONS = {
    RH_APPLY_AUTO_CALIB  = { type = "applyAuto" },
    RH_ROTOR_INC         = { param = "rotor", delta = 5, labelKey = "rh_ui_rotor_speed", fallback = "Rotor Speed" },
    RH_ROTOR_DEC         = { param = "rotor", delta = -5, labelKey = "rh_ui_rotor_speed", fallback = "Rotor Speed" },
    RH_CONCAVE_INC       = { param = "feeder", delta = 5, labelKey = "rh_ui_feeder_speed", fallback = "Concave Clearance" },
    RH_CONCAVE_DEC       = { param = "feeder", delta = -5, labelKey = "rh_ui_feeder_speed", fallback = "Concave Clearance" },
    RH_FAN_INC           = { param = "fan", delta = 5, labelKey = "rh_ui_fan_speed", fallback = "Fan Speed" },
    RH_FAN_DEC           = { param = "fan", delta = -5, labelKey = "rh_ui_fan_speed", fallback = "Fan Speed" },
    RH_UPPER_SIEVE_INC   = { param = "upperSieve", delta = 5, labelKey = "rh_ui_upper_sieve", fallback = "Upper Sieve" },
    RH_UPPER_SIEVE_DEC   = { param = "upperSieve", delta = -5, labelKey = "rh_ui_upper_sieve", fallback = "Upper Sieve" },
    RH_LOWER_SIEVE_INC   = { param = "lowerSieve", delta = 5, labelKey = "rh_ui_lower_sieve", fallback = "Lower Sieve" },
    RH_LOWER_SIEVE_DEC   = { param = "lowerSieve", delta = -5, labelKey = "rh_ui_lower_sieve", fallback = "Lower Sieve" },
    RH_TARGET_LOAD_INC   = { param = "targetEngineLoad", delta = 2, min = 70, max = 100, labelKey = "rh_target_load", fallback = "Target Engine Load" },
    RH_TARGET_LOAD_DEC   = { param = "targetEngineLoad", delta = -2, min = 70, max = 100, labelKey = "rh_target_load", fallback = "Target Engine Load" }
}

local RH_EXTERNAL_CONTROL_ACTION_ORDER = {
    "RH_APPLY_AUTO_CALIB",
    "RH_ROTOR_INC", "RH_ROTOR_DEC",
    "RH_CONCAVE_INC", "RH_CONCAVE_DEC",
    "RH_FAN_INC", "RH_FAN_DEC",
    "RH_UPPER_SIEVE_INC", "RH_UPPER_SIEVE_DEC",
    "RH_LOWER_SIEVE_INC", "RH_LOWER_SIEVE_DEC",
    "RH_TARGET_LOAD_INC", "RH_TARGET_LOAD_DEC"
}

---EN: Handles external keybind / button-box actions for combine calibration parameters.
---UA: Обробляє зовнішні дії (гарячі клавіші / панелі кнопок) для параметрів калібрування комбайна.
function RH_Combine.handleExternalControlAction(vehicle, actionName, inputValue, callbackState, isAnalog)
    local cfg = RH_EXTERNAL_CONTROL_ACTIONS[actionName]
    if not cfg then return end

    local combine = (vehicle and vehicle.spec_rh_Combine and vehicle.spec_rh_Combine.isRhCombine and vehicle)
        or (RH_Api and RH_Api.findCombine and RH_Api.findCombine(vehicle))
    if not combine or not combine.spec_rh_Combine then return end

    local spec = combine.spec_rh_Combine
    local mem = spec.combineMemory
    if not mem then return end

    local function showBrief(msg)
        if g_currentMission and g_currentMission.showBlinkingWarning then
            g_currentMission:showBlinkingWarning(msg, 1500)
        end
    end

    if cfg.type == "applyAuto" then
        if (spec.packageLevel or 1) < 4 then
            showBrief("Opti-Harvest AI (Tier 4) required")
            return
        end
        mem:requestAutoSettings()
        return
    end

    local settings = mem.currentSettings
    if not settings then return end

    local curVal = settings[cfg.param]
    if curVal == nil and cfg.param == "feeder" then
        curVal = settings.concave
    end
    if curVal == nil then return end

    local minVal = cfg.min or 0
    local maxVal = cfg.max or 100
    local newVal = math.max(minVal, math.min(maxVal, math.floor(curVal + cfg.delta + 0.5)))

    if mem:updateSetting(cfg.param, newVal) then
        local label = (g_i18n and cfg.labelKey and g_i18n:hasText(cfg.labelKey))
            and g_i18n:getText(cfg.labelKey) or cfg.fallback
        showBrief(string.format("%s: %d%%", label, newVal))
    end
end

---EN: Registers external calibration control actions on the active vehicle (hidden from F1 help box).
---UA: Реєструє зовнішні дії керування калібруванням на активній техніці (приховано з вікна підказок F1).
function RH_Combine.registerExternalControlActions(vehicle, actionEventsTable)
    if not vehicle or not actionEventsTable then return end
    for _, actionName in ipairs(RH_EXTERNAL_CONTROL_ACTION_ORDER) do
        local inputAction = InputAction[actionName]
        if inputAction then
            local _, eventId = vehicle:addActionEvent(
                actionEventsTable, inputAction, vehicle,
                RH_Combine.handleExternalControlAction,
                false, true, false, true, nil, nil, true, true
            )
            if eventId then
                g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_LOW)
                local l10nKey = "input_" .. actionName
                if g_i18n:hasText(l10nKey) then
                    g_inputBinding:setActionEventText(eventId, g_i18n:getText(l10nKey))
                end
                g_inputBinding:setActionEventTextVisibility(eventId, false)
            end
        end
    end
end

local function RH_globalOnRegisterActionEvents(vehicle, _, isActiveForInputIgnoreSelection)
    -- Skip if this is already a combine with our spec (handled by RH_Combine:onRegisterActionEvents)
    if not vehicle or vehicle.spec_rh_Combine or not vehicle.isClient then
        return
    end

    local currentFrame = (g_currentMission and g_currentMission.frameIndex) or (g_currentMission and g_currentMission.time) or g_time or 1
    if vehicle._rhActionEventsFrame == currentFrame then
        return
    end
    vehicle._rhActionEventsFrame = currentFrame

    -- Clear existing action events table for non-combine vehicle first
    if vehicle._rhActionEvents then
        vehicle:clearActionEventsTable(vehicle._rhActionEvents)
    end

    local root = (vehicle.getRootVehicle and vehicle:getRootVehicle()) or vehicle.rootVehicle or vehicle
    local isEntered = (vehicle.getIsEntered and vehicle:getIsEntered())
        or (vehicle.spec_enterable and vehicle.spec_enterable.isEntered)
        or (root and root.getIsEntered and root:getIsEntered())
        or (root and root.spec_enterable and root.spec_enterable.isEntered)

    -- Only register if the player is actively in this vehicle (even if an automated driver is active)
    local canRegister = isActiveForInputIgnoreSelection
        or vehicle.isActiveForInputIgnoreSelectionIgnoreAI
        or isEntered

    if not canRegister then
        return
    end

    -- Check if there's a combine with our spec in the hierarchy
    local function hasCombineInHierarchy(v, visited)
        if not v or visited[v] then return false end
        visited[v] = true
        if v.spec_rh_Combine and v.spec_rh_Combine.isRhCombine == true then return true end
        local r = (v.getRootVehicle and v:getRootVehicle()) or v.rootVehicle
        if r and hasCombineInHierarchy(r, visited) then return true end
        local a = (v.getAttacherVehicle and v:getAttacherVehicle()) or v.attacherVehicle
        if a and hasCombineInHierarchy(a, visited) then return true end
        if v.getAttachedImplements then
            for _, impl in ipairs(v:getAttachedImplements() or {}) do
                if impl.object and hasCombineInHierarchy(impl.object, visited) then return true end
            end
        end
        return false
    end

    local searchRoot = (vehicle.getRootVehicle and vehicle:getRootVehicle()) or vehicle.rootVehicle or vehicle
    local hasCombine = hasCombineInHierarchy(searchRoot, {})

    -- Register action events for this non-combine vehicle
    if not vehicle._rhActionEvents then
        vehicle._rhActionEvents = {}
    end

    if hasCombine then
        if InputAction.RH_OPEN_MENU then
            local _, eventId = vehicle:addActionEvent(vehicle._rhActionEvents, InputAction.RH_OPEN_MENU, vehicle,
                function(self)
                    if g_realisticHarvestManager then
                        g_realisticHarvestManager:toggleMenu(self)
                    end
                end, false, true, false, true, nil, nil, true, true)
            if eventId then
                g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_HIGH)
                if g_i18n:hasText("input_RH_OPEN_MENU") then
                    g_inputBinding:setActionEventText(eventId, g_i18n:getText("input_RH_OPEN_MENU"))
                end
                g_inputBinding:setActionEventTextVisibility(eventId, true)
            end
            -- RH_Debug.log("Combine", "RH: [NEXAT] Registered RH_OPEN_MENU for non-combine vehicle: " .. tostring(vehicle:getFullName()))
        end
        if InputAction.RH_TOGGLE_HUD then
            local _, eventId = vehicle:addActionEvent(vehicle._rhActionEvents, InputAction.RH_TOGGLE_HUD, vehicle,
                function()
                    if g_realisticHarvestManager then
                        g_realisticHarvestManager:toggleHUD()
                    end
                end, false, true, false, true, nil, nil, true, true)
            if eventId then
                g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_HIGH)
                if g_i18n:hasText("input_RH_TOGGLE_HUD") then
                    g_inputBinding:setActionEventText(eventId, g_i18n:getText("input_RH_TOGGLE_HUD"))
                end
                g_inputBinding:setActionEventTextVisibility(eventId, true)
            end
        end
    end
    -- Harvest History & Fleet Telemetry Menu is globally accessible in ANY entered vehicle (tractor, car, truck, etc.)
    if InputAction.RH_OPEN_HARVEST_MENU then
        local _, eventId = vehicle:addActionEvent(vehicle._rhActionEvents, InputAction.RH_OPEN_HARVEST_MENU, vehicle,
            function(self)
                if g_realisticHarvestManager then
                    g_realisticHarvestManager:showHarvestHistoryGUI(self)
                end
            end, false, true, false, true, nil, nil, true, true)
        if eventId then
            g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_NORMAL)
            if g_i18n:hasText("input_RH_OPEN_HARVEST_MENU") then
                g_inputBinding:setActionEventText(eventId, g_i18n:getText("input_RH_OPEN_HARVEST_MENU"))
            end
            g_inputBinding:setActionEventTextVisibility(eventId, true)
        end
    end
    if hasCombine then
        if InputAction.RH_TOGGLE_MOUSE_CURSOR then
            local _, eventId = vehicle:addActionEvent(vehicle._rhActionEvents, InputAction.RH_TOGGLE_MOUSE_CURSOR, vehicle,
                function(self)
                    if g_realisticHarvestManager then
                        g_realisticHarvestManager:toggleMouseCursor(self)
                    end
                end, false, true, false, true, nil, nil, true, true)
            if eventId then
                g_inputBinding:setActionEventTextPriority(eventId, GS_PRIO_NORMAL)
                if g_i18n:hasText("input_RH_TOGGLE_MOUSE_CURSOR") then
                    g_inputBinding:setActionEventText(eventId, g_i18n:getText("input_RH_TOGGLE_MOUSE_CURSOR"))
                end
                g_inputBinding:setActionEventTextVisibility(eventId, true)
            end
        end
        RH_Combine.registerExternalControlActions(vehicle, vehicle._rhActionEvents)
    end

end

---EN: Applies global action event hooks to non-combine vehicles across Enterable, Drivable, and Vehicle classes.
---UA: Застосовує глобальні хуки реєстрації подій для транспорту без спеціалізації комбайна (Enterable, Drivable, Vehicle).
function RH_Combine.applyGlobalVehicleHooks()
    if RH_Combine._globalVehicleHooksApplied then
        return
    end

    local hookedAny = false

    -- 1. Hook Enterable specialization object from g_specializationManager (native to all enterable machinery in FS25)
    local enterableSpec = (g_specializationManager and g_specializationManager:getSpecializationObjectByName("enterable"))
        or _G.Enterable
    if enterableSpec and enterableSpec.onRegisterActionEvents then
        enterableSpec.onRegisterActionEvents = Utils.appendedFunction(
            enterableSpec.onRegisterActionEvents,
            RH_globalOnRegisterActionEvents
        )
        rh_log("RH [Combine]: Global Enterable.onRegisterActionEvents hook applied.")
        hookedAny = true
    end
    if enterableSpec and enterableSpec.onLeaveVehicle then
        enterableSpec.onLeaveVehicle = Utils.appendedFunction(
            enterableSpec.onLeaveVehicle,
            function(vehicle)
                if not vehicle or not vehicle.isClient then return end
                if vehicle._rhActionEvents then
                    vehicle:clearActionEventsTable(vehicle._rhActionEvents)
                end
                if g_realisticHarvestManager then
                    if g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                        g_realisticHarvestManager.calibrationGUI:close()
                    end
                end
            end
        )
        rh_log("RH [Combine]: Global Enterable.onLeaveVehicle hook applied.")
        hookedAny = true
    end

    -- 2. Hook Drivable specialization object from g_specializationManager as reinforcement
    local drivableSpec = (g_specializationManager and g_specializationManager:getSpecializationObjectByName("drivable"))
        or _G.Drivable
    if drivableSpec and drivableSpec.onRegisterActionEvents then
        drivableSpec.onRegisterActionEvents = Utils.appendedFunction(
            drivableSpec.onRegisterActionEvents,
            RH_globalOnRegisterActionEvents
        )
        rh_log("RH [Combine]: Global Drivable.onRegisterActionEvents hook applied.")
        hookedAny = true
    end
    if drivableSpec and drivableSpec.updateVehiclePhysics and not RH_Combine._drivablePhysicsHooked then
        drivableSpec.updateVehiclePhysics = Utils.overwrittenFunction(
            drivableSpec.updateVehiclePhysics,
            function(vehicle, superFunc, axisForward, axisSide, doHandbrake, dt)
                if vehicle == nil or vehicle.spec_rh_Combine ~= nil then
                    return superFunc(vehicle, axisForward, axisSide, doHandbrake, dt)
                end
                local attSpec = vehicle.spec_attacherJoints
                if attSpec == nil or attSpec.attachedImplements == nil or #attSpec.attachedImplements == 0 then
                    return superFunc(vehicle, axisForward, axisSide, doHandbrake, dt)
                end
                return RH_Combine.updateVehiclePhysics(vehicle, superFunc, axisForward, axisSide, doHandbrake, dt)
            end
        )
        RH_Combine._drivablePhysicsHooked = true
        rh_log("RH [Combine]: Global Drivable.updateVehiclePhysics hook applied for trailed/modular carriers.")
        hookedAny = true
    end

    -- 3. Hook Vehicle.registerActionEvents as context-wrapped fallback
    if Vehicle and Vehicle.registerActionEvents then
        Vehicle.registerActionEvents = Utils.appendedFunction(
            Vehicle.registerActionEvents,
            function(vehicle)
                if not vehicle or vehicle.spec_rh_Combine or not vehicle.isClient then
                    return
                end
                local currentFrame = (g_currentMission and g_currentMission.frameIndex) or (g_currentMission and g_currentMission.time) or g_time or 1
                if vehicle._rhActionEventsFrame == currentFrame then
                    return
                end
                local canRegister = (vehicle.getIsActiveForInput and vehicle:getIsActiveForInput(true))
                    or (vehicle.getIsEntered and vehicle:getIsEntered())
                    or (vehicle.spec_enterable and vehicle.spec_enterable.isEntered)
                if canRegister and g_inputBinding and InputAction and InputAction.RH_OPEN_HARVEST_MENU then
                    local contextName = Vehicle.INPUT_CONTEXT_NAME or "VEHICLE"
                    g_inputBinding:beginActionEventsModification(contextName)
                    RH_globalOnRegisterActionEvents(vehicle, true, true)
                    g_inputBinding:endActionEventsModification()
                end
            end
        )
        rh_log("RH [Combine]: Global Vehicle.registerActionEvents context-wrapped fallback hook applied.")
        hookedAny = true
    end

    if hookedAny then
        RH_Combine._globalVehicleHooksApplied = true
    end
end

-- Try applying global hooks immediately at script load time
RH_Combine.applyGlobalVehicleHooks()

-- ============================================================================
-- INPUT MANAGEMENT
-- ============================================================================

-- Реєстрація UserActionEvents при вході в техніку
function RH_Combine:onRegisterActionEvents(isActiveForInput, isActiveForInputIgnoreSelection)
    if self.isClient then
        local spec = self.spec_rh_Combine
        if not spec or spec.isRhCombine ~= true then
            return
        end
        self:clearActionEventsTable(spec.actionEvents)
        spec._lastRevPromptVisible = nil

        -- EN: Allow registration when player is inside the combine, even while an automated worker is operating it.
        -- UA: Дозволяємо реєстрацію коли гравець у комбайні, навіть якщо ним керує автоматичний водій.
        local root = (self.getRootVehicle and self:getRootVehicle()) or self.rootVehicle
        local canRegister = isActiveForInputIgnoreSelection
            or self.isActiveForInputIgnoreSelectionIgnoreAI
            or (self.getIsEntered and self:getIsEntered())
            or (root and root.getIsEntered and root:getIsEntered())

        if canRegister then
            -- Реєструємо дію Відкриття Меню (RShift+K)
            if InputAction.RH_OPEN_MENU then
                local _, menuEventId = self:addActionEvent(spec.actionEvents, InputAction.RH_OPEN_MENU, self, RH_Combine.actionOpenMenu, false, true, false, true, nil, nil, true, true)
                if menuEventId then
                    g_inputBinding:setActionEventTextPriority(menuEventId, GS_PRIO_HIGH)
                    if g_i18n:hasText("input_RH_OPEN_MENU") then
                        g_inputBinding:setActionEventText(menuEventId, g_i18n:getText("input_RH_OPEN_MENU"))
                    end
                    g_inputBinding:setActionEventTextVisibility(menuEventId, true)
                end
            end
            -- Реєструємо дію Перемикання HUD (RShift+H)
            if InputAction.RH_TOGGLE_HUD then
                local _, hudEventId = self:addActionEvent(spec.actionEvents, InputAction.RH_TOGGLE_HUD, self, RH_Combine.actionToggleHUD, false, true, false, true, nil, nil, true, true)
                if hudEventId then
                    g_inputBinding:setActionEventTextPriority(hudEventId, GS_PRIO_HIGH)
                    if g_i18n:hasText("input_RH_TOGGLE_HUD") then
                        g_inputBinding:setActionEventText(hudEventId, g_i18n:getText("input_RH_TOGGLE_HUD"))
                    end
                    g_inputBinding:setActionEventTextVisibility(hudEventId, true)
                end
            end
            -- Реєструємо дію Відкриття Журналу Врожаю (RShift+J)
            if InputAction.RH_OPEN_HARVEST_MENU then
                local _, hMenuEventId = self:addActionEvent(spec.actionEvents, InputAction.RH_OPEN_HARVEST_MENU, self, RH_Combine.actionOpenHarvestMenu, false, true, false,
                    true, nil, nil, true, true)
                if hMenuEventId then
                    g_inputBinding:setActionEventTextPriority(hMenuEventId, GS_PRIO_NORMAL)
                    if g_i18n:hasText("input_RH_OPEN_HARVEST_MENU") then
                        g_inputBinding:setActionEventText(hMenuEventId, g_i18n:getText("input_RH_OPEN_HARVEST_MENU"))
                    end
                    g_inputBinding:setActionEventTextVisibility(hMenuEventId, true)
                end
            end
            -- Реєструємо дію Швидкого Скидання Одометра (Затискання RShift+R)
            if InputAction.RH_QUICK_RESET_TRIP then
                local _, resetEventId = self:addActionEvent(spec.actionEvents, InputAction.RH_QUICK_RESET_TRIP, self, RH_Combine.actionQuickResetTrip, true, true, false, true, nil, nil, true, true)
                if resetEventId then
                    g_inputBinding:setActionEventTextPriority(resetEventId, GS_PRIO_LOW)
                    if g_i18n:hasText("input_RH_QUICK_RESET_TRIP") then
                        g_inputBinding:setActionEventText(resetEventId, g_i18n:getText("input_RH_QUICK_RESET_TRIP"))
                    end
                    g_inputBinding:setActionEventTextVisibility(resetEventId, false)
                end
            end
            -- Реєструємо дію Перемикання Курсора Миші (MMB / Middle Mouse Click)
            if InputAction.RH_TOGGLE_MOUSE_CURSOR then
                local _, cursorEventId = self:addActionEvent(spec.actionEvents, InputAction.RH_TOGGLE_MOUSE_CURSOR, self, RH_Combine.actionToggleMouseCursor, false, true, false,
                    true, nil, nil, true, true)
                if cursorEventId then
                    g_inputBinding:setActionEventTextPriority(cursorEventId, GS_PRIO_NORMAL)
                    if g_i18n:hasText("input_RH_TOGGLE_MOUSE_CURSOR") then
                        g_inputBinding:setActionEventText(cursorEventId, g_i18n:getText("input_RH_TOGGLE_MOUSE_CURSOR"))
                    end
                    g_inputBinding:setActionEventTextVisibility(cursorEventId, true)
                end
            end
            -- Реєструємо дію Реверсу Жаткового Шнека / Барабана (Утримання RShift+B)
            if InputAction.RH_REVERSE_FEEDER then
                local _, revEventId = self:addActionEvent(spec.actionEvents, InputAction.RH_REVERSE_FEEDER, self, RH_Combine.actionReverseFeeder, true, true, true, true, nil, nil, true, true)
                if revEventId then
                    g_inputBinding:setActionEventTextPriority(revEventId, GS_PRIO_HIGH)
                    if g_i18n:hasText("input_RH_REVERSE_FEEDER") then
                        g_inputBinding:setActionEventText(revEventId, g_i18n:getText("input_RH_REVERSE_FEEDER"))
                    end
                    g_inputBinding:setActionEventTextVisibility(revEventId, false)
                    spec._lastRevPromptVisible = false
                end
            end
            RH_Combine.registerExternalControlActions(self, spec.actionEvents)
        end
    end
end

function RH_Combine:actionOpenMenu(actionName, inputValue, callbackState, isAnalog)
    if g_realisticHarvestManager then
        g_realisticHarvestManager:toggleMenu(self)
    end
end

function RH_Combine:actionOpenHarvestMenu(actionName, inputValue, callbackState, isAnalog)
    if g_realisticHarvestManager then
        g_realisticHarvestManager:showHarvestHistoryGUI(self)
    end
end

function RH_Combine:actionQuickResetTrip(actionName, inputValue, callbackState, isAnalog)
    local spec = self.spec_rh_Combine
    if not spec then return end
    if inputValue > 0 then
        spec.isHoldingReset = true
    else
        spec.isHoldingReset = false
        spec.resetHoldTimer = 0
        spec.resetHoldProgress = 0
    end
end

function RH_Combine:actionToggleHUD(actionName, inputValue, callbackState, isAnalog)
    if g_realisticHarvestManager then
        g_realisticHarvestManager:toggleHUD()
    end
end

function RH_Combine:actionToggleMouseCursor(actionName, inputValue, callbackState, isAnalog)
    if g_realisticHarvestManager then
        g_realisticHarvestManager:toggleMouseCursor(self)
    end
end

function RH_Combine:actionReverseFeeder(actionName, inputValue, callbackState, isAnalog)
    local spec = self.spec_rh_Combine
    if not spec or not spec.cloggingSystem then return end

    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    if settings and settings.cloggingMode == 1 then
        spec.isHoldingReverseFeeder = false
        return
    end

    local isDown = (inputValue or 0) > 0
    if spec.isHoldingReverseFeeder == isDown then
        return
    end
    spec.isHoldingReverseFeeder = isDown

    if isDown then
        local cState = (spec.data and spec.data.clogState) or 0
        if cState == 3 and settings and settings.cloggingMode == 3 then
            local msg = (g_i18n and g_i18n:hasText("rh_clog_warn_need_onfoot") and g_i18n:getText("rh_clog_warn_need_onfoot"))
                or "Hard blockage! Exit cab and clear blockage near feeder manually!"
            if g_currentMission and g_currentMission.showBlinkingWarning then
                g_currentMission:showBlinkingWarning(msg, 2500)
            end
        elseif ((self.getLastSpeed and self:getLastSpeed()) or 0) >= 1.2 and ((spec.data and spec.data.clogLevel) or 0) > 0 then
            local msg = (g_i18n and g_i18n:hasText("rh_clog_warn_stop_first") and g_i18n:getText("rh_clog_warn_stop_first"))
                or "Stop the combine completely before reversing the feeder!"
            if g_currentMission and g_currentMission.showBlinkingWarning then
                g_currentMission:showBlinkingWarning(msg, 2000)
            end
        end
    end

    if g_server ~= nil then
        spec.cloggingSystem:setPlayerReversing(self, isDown)
    elseif g_client and g_client:getServerConnection() then
        g_client:getServerConnection():sendEvent(RH_ClogActionEvent.new(self, RH_ClogActionEvent.ACTION_SET_REVERSING, isDown))
    end
end

-- EN: Self-healing check on vehicle enter: ensure indoor cameras keep allowTranslation = false.
-- UA: Самозцілення при вході в комбайн: гарантуємо, що салонні камери мають allowTranslation = false.
function RH_Combine:onEnterVehicle(isControlling)
    if self.isClient and self.spec_rh_Combine ~= nil then
        RH_Combine.syncDashboardBridge(self, self.spec_rh_Combine, true)
    end
    if self.isClient and self.spec_enterable and self.spec_enterable.cameras then
        for _, camera in pairs(self.spec_enterable.cameras) do
            local isIndoor = camera.isInside or (camera.rotateNode ~= nil and camera.rotateNode == camera.cameraNode)
            if isIndoor then
                if camera.allowTranslation then
                    camera.allowTranslation = false
                end
                if camera.origTransX ~= nil and camera.origTransY ~= nil and camera.origTransZ ~= nil then
                    if camera.transX ~= camera.origTransX or camera.transY ~= camera.origTransY or camera.transZ ~= camera.origTransZ then
                        camera.transX = camera.origTransX
                        camera.transY = camera.origTransY
                        camera.transZ = camera.origTransZ
                        if camera.cameraNode and entityExists(camera.cameraNode) then
                            setTranslation(camera.cameraNode, camera.origTransX, camera.origTransY, camera.origTransZ)
                        end
                    end
                end
            end
        end
    end
end

-- EN: Clean up cursor, camera states, and audio when leaving the vehicle.
-- UA: Очищаємо стани курсора, камери та звуків при виході з транспортного засобу.
function RH_Combine:onLeaveVehicle(wasEntered)
    if self.isServer and self.spec_rh_Combine ~= nil and self.spec_rh_Combine.cloggingSystem ~= nil then
        if self.spec_rh_Combine.cloggingSystem.isPlayerReversing == true then
            self.spec_rh_Combine.cloggingSystem:setPlayerReversing(self, false)
            RH_Combine.syncCloggingData(self, self.spec_rh_Combine)
            RH_Combine.raiseDataDirty(self)
        end
    end
    if self.isClient then
        local spec_rh = self.spec_rh_Combine
        local wasReversing = spec_rh ~= nil and (
            spec_rh.isHoldingReverseFeeder == true
            or (spec_rh.cloggingSystem ~= nil and spec_rh.cloggingSystem.isPlayerReversing == true)
        )
        if spec_rh then
            spec_rh.isHoldingReverseFeeder = false
            if spec_rh.samples and g_soundManager then
                for _, s in pairs(spec_rh.samples) do
                    if s then g_soundManager:stopSample(s) end
                end
            end
        end
        if g_server ~= nil and spec_rh and spec_rh.cloggingSystem then
            spec_rh.cloggingSystem:setPlayerReversing(self, false)
        elseif g_client and g_client:getServerConnection() and wasReversing then
            g_client:getServerConnection():sendEvent(RH_ClogActionEvent.new(self, RH_ClogActionEvent.ACTION_SET_REVERSING, false))
        end

        if g_realisticHarvestManager then
            if g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                g_realisticHarvestManager.calibrationGUI:close()
            end
            if g_realisticHarvestManager.isCursorVisible then
                g_realisticHarvestManager:setMouseCursorVisible(false, self)
            end
        end
        if self.spec_enterable and self.spec_enterable.cameras then
            for _, camera in pairs(self.spec_enterable.cameras) do
                camera.isRotatable = true
                local isIndoor = camera.isInside or (camera.rotateNode ~= nil and camera.rotateNode == camera.cameraNode)
                if isIndoor then
                    camera.allowTranslation = false
                    if camera.origTransX ~= nil and camera.origTransY ~= nil and camera.origTransZ ~= nil then
                        camera.transX = camera.origTransX
                        camera.transY = camera.origTransY
                        camera.transZ = camera.origTransZ
                        if camera.cameraNode and entityExists(camera.cameraNode) then
                            setTranslation(camera.cameraNode, camera.origTransX, camera.origTransY, camera.origTransZ)
                        end
                    end
                else
                    camera.allowTranslation = true
                end
                camera.allowZoom = true
                if camera.rotSpeed == 0 and camera._rhSavedRotSpeed then
                    camera.rotSpeed = camera._rhSavedRotSpeed
                    camera._rhSavedRotSpeed = nil
                end
            end
        end
    end
end
