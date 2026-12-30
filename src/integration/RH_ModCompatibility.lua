-- ============================================================================
-- RH_ModCompatibility.lua
-- Realistic Harvesting Mod - External Input & Overlay Compatibility Layer (FS25)
-- ============================================================================
-- Handles runtime compatibility and event mediation with auxiliary vehicle
-- interaction managers and mouse cursor overlays to ensure seamless UI priority.
-- ============================================================================

RH_ModCompatibility = {}
RH_ModCompatibility.isInitialized = false
RH_ModCompatibility.isICHooked = false
RH_ModCompatibility.isVMCHooked = false
RH_ModCompatibility.hasExternalCloggingMod = false
RH_ModCompatibility.externalCloggingModName = nil

local _integrityBaseline = nil
local _rhModEnv = (type(getfenv) == "function") and getfenv(0) or nil
local _globalScopeEnv = (_rhModEnv and rawget(_rhModEnv, "_G")) or _G

function RH_ModCompatibility.registerIntegrityBaseline(entries)
    if _integrityBaseline ~= nil or type(entries) ~= "table" then
        return
    end
    _integrityBaseline = entries
end

--- Formats a technical mod identifier into a user-friendly "Title (modName)" label when available.
---@param modName string|nil
---@return string|nil
function RH_ModCompatibility.formatModLabel(modName)
    if type(modName) ~= "string" or modName == "" then
        return nil
    end
    if g_modManager ~= nil and type(g_modManager.getModByName) == "function" then
        local modItem = g_modManager:getModByName(modName)
        if modItem ~= nil and type(modItem.title) == "string" and modItem.title ~= "" and modItem.title ~= modName then
            return string.format("%s (%s)", modItem.title, modName)
        end
    end
    return modName
end

local function extractModNameFromEnv(env)
    if type(env) ~= "table" or env == _rhModEnv or env == _globalScopeEnv then
        return nil
    end

    local directName = rawget(env, "g_currentModName")
    if type(directName) == "string" and directName ~= "" and directName ~= "FS25_RealisticHarvesting" then
        return directName
    end

    local directDir = rawget(env, "g_currentModDirectory")
    if type(directDir) == "string" and directDir ~= "" and Utils ~= nil and type(Utils.getModNameAndBaseDirectory) == "function" then
        local dirMod = Utils.getModNameAndBaseDirectory(directDir)
        if type(dirMod) == "string" and dirMod ~= "" and dirMod ~= "FS25_RealisticHarvesting" then
            return dirMod
        end
    end

    if type(g_modIsLoaded) == "table" and _rhModEnv ~= nil then
        for loadedModName, isLoaded in pairs(g_modIsLoaded) do
            if isLoaded == true and loadedModName ~= "FS25_RealisticHarvesting" and _rhModEnv[loadedModName] == env then
                return tostring(loadedModName)
            end
        end
    end

    return nil
end

local function inspectCallableSource(targetFn, baselineFn)
    if type(targetFn) ~= "function" or targetFn == baselineFn then
        return nil, nil
    end

    if type(getfenv) == "function" then
        local envMod = extractModNameFromEnv(getfenv(targetFn))
        if envMod ~= nil then
            return envMod, nil
        end
    end

    return nil, nil
end

function RH_ModCompatibility.checkRuntimeIntegrity()
    if _integrityBaseline == nil then
        return false, nil, nil
    end
    local modified = nil
    local culprits = nil
    local seenCulprits = nil

    local function addCulprit(label)
        if type(label) ~= "string" or label == "" then
            return
        end
        culprits = culprits or {}
        seenCulprits = seenCulprits or {}
        if not seenCulprits[label] then
            seenCulprits[label] = true
            table.insert(culprits, label)
        end
    end

    for _, entry in ipairs(_integrityBaseline) do
        if entry.tbl ~= nil and entry.fn ~= nil and entry.tbl[entry.key] ~= entry.fn then
            modified = modified or {}
            local modName, srcPath = inspectCallableSource(entry.tbl[entry.key], entry.fn)
            local culpritLabel = modName and RH_ModCompatibility.formatModLabel(modName) or nil
            if culpritLabel ~= nil then
                addCulprit(culpritLabel)
                table.insert(modified, string.format("%s [%s]", entry.name, culpritLabel))
            elseif srcPath ~= nil then
                addCulprit(srcPath)
                table.insert(modified, string.format("%s [%s]", entry.name, srcPath))
            else
                table.insert(modified, entry.name)
            end
        end
    end

    if modified ~= nil and #modified > 0 then
        -- Secondary fallback: if wrapper internals are opaque in sandbox, check loaded clogging addons by signature.
        if culprits == nil then
            local hasExtClog, extClogName = RH_ModCompatibility.detectExternalCloggingMod()
            if hasExtClog and extClogName ~= nil then
                local label = RH_ModCompatibility.formatModLabel(extClogName) or extClogName
                addCulprit(label)
            end
        end
        return true, modified, culprits
    end
    return false, nil, nil
end

--- Detects mutually exclusive combine physics and speed controller specializations loaded alongside RH.
---@return boolean isConflicting
---@return string|nil conflictSource
function RH_ModCompatibility.checkConflictingCombineMods()
    if g_modIsLoaded ~= nil and g_modIsLoaded["FS25_RealisticCombine"] == true then
        return true, "FS25_RealisticCombine"
    end

    local env = (type(getfenv) == "function") and getfenv(0) or _G
    local rcl = env and env["RCLInstaller"]
    if type(rcl) == "table" and rcl.installed == true then
        return true, tostring(rcl.MOD_NAME or "RCLCombineAutomation")
    end

    if g_specializationManager ~= nil then
        local specs = (type(g_specializationManager.getSpecializations) == "function" and g_specializationManager:getSpecializations())
            or g_specializationManager.specializations
        if type(specs) == "table" then
            local suffix = ".RCLCombineAutomation"
            local suffixLen = #suffix
            for specName, _ in pairs(specs) do
                local nameStr = tostring(specName)
                if nameStr == "RCLCombineAutomation" or nameStr:sub(-suffixLen) == suffix then
                    return true, nameStr
                end
            end
        end
    end

    return false, nil
end

--- Detects an external harvester clogging/blockage addon to prevent double-jamming.
---@return boolean detected
---@return string|nil sourceName
function RH_ModCompatibility.detectExternalCloggingMod()
    if g_modIsLoaded ~= nil then
        for modName, loaded in pairs(g_modIsLoaded) do
            if loaded == true and modName ~= "FS25_RealisticHarvesting" then
                local low = string.lower(tostring(modName))
                if low:find("clog", 1, true) or low:find("verstopf", 1, true) or low:find("harvesterjam", 1, true) then
                    return true, tostring(modName)
                end
            end
        end
    end

    if g_specializationManager ~= nil then
        local specs = (type(g_specializationManager.getSpecializations) == "function" and g_specializationManager:getSpecializations())
            or g_specializationManager.specializations
        if type(specs) == "table" then
            for specName, _ in pairs(specs) do
                local low = string.lower(tostring(specName))
                if not low:find("rh", 1, true) and (low:find("clog", 1, true) or low:find("verstopf", 1, true)) then
                    return true, tostring(specName)
                end
            end
        end
    end

    return false, nil
end

function RH_ModCompatibility.init()
    local extDetected, extModName = RH_ModCompatibility.detectExternalCloggingMod()
    RH_ModCompatibility.hasExternalCloggingMod = extDetected
    RH_ModCompatibility.externalCloggingModName = extModName

    RH_ModCompatibility.hookInteractiveControl()
    RH_ModCompatibility.hookVehicleMouseCursor()

    if RH_ModCompatibility.isInitialized then
        return
    end

    RH_ModCompatibility.isInitialized = true
    rh_log(string.format("RH [Compat]: Compatibility layer initialized (externalClog=%s, name=%s).",
        tostring(RH_ModCompatibility.hasExternalCloggingMod), tostring(RH_ModCompatibility.externalCloggingModName)))
end

--- Hook interactive vehicle controller systems
function RH_ModCompatibility.hookInteractiveControl()
    if RH_ModCompatibility.isICHooked then
        return
    end

    if InteractiveControl ~= nil then
        if type(InteractiveControl.isIndoorActive) == "function" then
            InteractiveControl.isIndoorActive = Utils.overwrittenFunction(
                InteractiveControl.isIndoorActive,
                function(self, superFunc)
                    if g_realisticHarvestManager and g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                        return false
                    end
                    return superFunc(self)
                end
            )
        end

        if type(InteractiveControl.isInteractiveControlActivated) == "function" then
            InteractiveControl.isInteractiveControlActivated = Utils.overwrittenFunction(
                InteractiveControl.isInteractiveControlActivated,
                function(self, superFunc)
                    if g_realisticHarvestManager and g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                        return false
                    end
                    return superFunc(self)
                end
            )
        end

        if type(InteractiveControl.updateInteractiveController) == "function" then
            InteractiveControl.updateInteractiveController = Utils.overwrittenFunction(
                InteractiveControl.updateInteractiveController,
                function(self, superFunc, isIndoor, isOutdoor, hasInput)
                    if g_realisticHarvestManager and g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                        return superFunc(self, false, false, false)
                    end
                    return superFunc(self, isIndoor, isOutdoor, hasInput)
                end
            )
        end

        if type(InteractiveControl.setMissionActiveController) == "function" then
            InteractiveControl.setMissionActiveController = Utils.overwrittenFunction(
                InteractiveControl.setMissionActiveController,
                function(self, superFunc, activeController)
                    if g_realisticHarvestManager and g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                        return superFunc(self, nil)
                    end
                    return superFunc(self, activeController)
                end
            )
        end

        RH_ModCompatibility.isICHooked = true
        rh_log("RH [Compat]: Successfully hooked interactive vehicle controller.")
    end

    if not RH_ModCompatibility.isICManagerHooked and InteractiveControlManager ~= nil and type(InteractiveControlManager.onActionEventExecute) == "function" then
        InteractiveControlManager.onActionEventExecute = Utils.overwrittenFunction(
            InteractiveControlManager.onActionEventExecute,
            function(self, superFunc, ...)
                if g_realisticHarvestManager and g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                    return
                end
                return superFunc(self, ...)
            end
        )
        RH_ModCompatibility.isICManagerHooked = true
    end
end

--- Hook vehicle mouse cursor overlay
function RH_ModCompatibility.hookVehicleMouseCursor()
    if RH_ModCompatibility.isVMCHooked then
        return
    end

    if VMC_CursorOverlayGui ~= nil then
        if type(VMC_CursorOverlayGui.open) == "function" then
            VMC_CursorOverlayGui.open = Utils.overwrittenFunction(
                VMC_CursorOverlayGui.open,
                function(self, superFunc, vehicle)
                    if g_realisticHarvestManager and g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                        return false
                    end
                    return superFunc(self, vehicle)
                end
            )
        end

        if type(VMC_CursorOverlayGui.mouseEvent) == "function" then
            VMC_CursorOverlayGui.mouseEvent = Utils.overwrittenFunction(
                VMC_CursorOverlayGui.mouseEvent,
                function(self, superFunc, posX, posY, isDown, isUp, button)
                    if g_realisticHarvestManager and g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                        return false
                    end
                    return superFunc(self, posX, posY, isDown, isUp, button)
                end
            )
        end

        if type(VMC_CursorOverlayGui.draw) == "function" then
            VMC_CursorOverlayGui.draw = Utils.overwrittenFunction(
                VMC_CursorOverlayGui.draw,
                function(self, superFunc, ...)
                    if g_realisticHarvestManager and g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                        return
                    end
                    return superFunc(self, ...)
                end
            )
        end

        RH_ModCompatibility.isVMCHooked = true
        rh_log("RH [Compat]: Successfully hooked vehicle mouse cursor overlay.")
    end
end

--- Called immediately when RH Calibration GUI opens
function RH_ModCompatibility.onCalibrationGUIOpened()
    -- Ensure hooks are in place (in case auxiliary scripts loaded late)
    RH_ModCompatibility.hookInteractiveControl()
    RH_ModCompatibility.hookVehicleMouseCursor()

    -- 1. If IC manager is active, clear active controller and unregister exclusive click action event
    if g_currentMission and g_currentMission.interactiveControl then
        if type(g_currentMission.interactiveControl.setActiveInteractiveController) == "function" then
            g_currentMission.interactiveControl:setActiveInteractiveController(nil)
        end
        if type(g_currentMission.interactiveControl.unregisterActionEvents) == "function" then
            g_currentMission.interactiveControl:unregisterActionEvents()
        end
    end

    -- 2. If VehicleMouseCursor is active, close its fullscreen cursor overlay and drop ownership
    if VehicleMouseCursor ~= nil then
        if VehicleMouseCursor._cursorGui ~= nil and VehicleMouseCursor._cursorGui.isOpen and type(VehicleMouseCursor._cursorGui.close) == "function" then
            VehicleMouseCursor._cursorGui:close()
        end
        VehicleMouseCursor._cursorOwned = false
    end
end

local function getExternalNamespace(modName, globalSymbol, fallbackFn)
    -- Index mod env directly (via __index metatable), avoiding rawget which bypasses parent engine globals in FS25
    if _G ~= nil then
        local modEnv = _G[modName]
        if type(modEnv) == "table" and modEnv[globalSymbol] ~= nil then
            return modEnv[globalSymbol]
        end
        if _G[globalSymbol] ~= nil then
            return _G[globalSymbol]
        end
    end
    if type(getfenv) == "function" then
        local rootEnv = getfenv(0)
        if rootEnv ~= nil then
            local modEnv = rootEnv[modName]
            if type(modEnv) == "table" and modEnv[globalSymbol] ~= nil then
                return modEnv[globalSymbol]
            end
            if rootEnv[globalSymbol] ~= nil then
                return rootEnv[globalSymbol]
            end
        end
        if type(fallbackFn) == "function" then
            local fnEnv = getfenv(fallbackFn)
            if fnEnv ~= nil and fnEnv[globalSymbol] ~= nil then
                return fnEnv[globalSymbol]
            end
        end
    end
    return nil
end

--- Returns true when an interactive external vehicle HUD or dropdown overlay covers (posX, posY),
--- so lower HUD layers yield mouse input without stealing clicks.
---@param posX number
---@param posY number
---@param vehicle table|nil
---@return boolean
function RH_ModCompatibility.isExternalHudBlockingMouse(posX, posY, vehicle)
    if not posX or not posY then
        return false
    end

    local controlled = g_currentMission and g_currentMission.controlledVehicle
    local target = controlled or vehicle
    local cursorVisible = g_inputBinding and g_inputBinding.getShowMouseCursor and g_inputBinding:getShowMouseCursor()

    if cursorVisible then
        local adFn = (target and (target.startAutoDrive or target.getCanAdTakeControl))
            or (vehicle and (vehicle.startAutoDrive or vehicle.getCanAdTakeControl))
        local adNs = getExternalNamespace("FS25_AutoDrive", "AutoDrive", adFn)
        if type(adNs) == "table" and adNs.Hud ~= nil then
            if adNs.Hud.isMoving == true then
                return true
            end
            local isHudInputActive = (adNs.isMouseActiveForHud == nil) or adNs.isMouseActiveForHud()
            if isHudInputActive and type(adNs.Hud.isMouseOverHud) == "function" and adNs.Hud:isMouseOverHud(posX, posY) then
                return true
            end
            if isHudInputActive and adNs.pullDownListExpanded ~= nil and adNs.pullDownListExpanded ~= 0 then
                return true
            end
        end
    end

    if target ~= nil then
        if type(target.getIsMouseOverCpHud) == "function" and target:getIsMouseOverCpHud() then
            return true
        end
        local cpHud = (type(target.getCpHud) == "function" and target:getCpHud())
            or (target.spec_cpHud and target.spec_cpHud.hud)
        if cpHud ~= nil and type(cpHud.getIsOpen) == "function" and cpHud:getIsOpen() then
            if type(cpHud.isMouseOverArea) == "function" and cpHud:isMouseOverArea(posX, posY) then
                return true
            end
        end
    end

    return false
end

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

---EN: Scheduled runtime integrity & conflicting-combine-mod detection (3.5s and 12s stages).
---UA: Планова перевірка цілісності та конфліктних модів комбайна (етапи 3.5с і 12с).
function RH_ModCompatibility.updateRuntimeChecks(mgr, dt, isClient)
    if not mgr or (mgr._integrityWarned and mgr._conflictWarned) then
        return
    end
    if (mgr._integrityCheckStage or 0) >= 2 and not mgr._integrityPendingModal and not mgr._conflictPendingModal then
        return
    end

    mgr._integrityCheckTimer = (mgr._integrityCheckTimer or 0) + (dt or 0)
    mgr._integrityCheckStage = mgr._integrityCheckStage or 0
    local shouldProbe = false
    local isInitialStage = false
    if mgr._integrityCheckStage == 0 and mgr._integrityCheckTimer >= 3500 then
        mgr._integrityCheckStage = 1
        shouldProbe = true
        isInitialStage = true
    elseif mgr._integrityCheckStage == 1 and mgr._integrityCheckTimer >= 12000 then
        mgr._integrityCheckStage = 2
        shouldProbe = true
    end

    if shouldProbe then
        if not mgr._integrityWarned and RH_ModCompatibility.checkRuntimeIntegrity then
            local isTampered, tamperedList, culpritList = RH_ModCompatibility.checkRuntimeIntegrity()
            if isTampered and tamperedList then
                mgr._integrityTamperedList = tamperedList
                mgr._integrityCulprits = culpritList
                if not mgr._integrityLogged then
                    mgr._integrityLogged = true
                    local culpritSummary = (culpritList ~= nil and #culpritList > 0)
                        and table.concat(culpritList, ", ")
                        or "unresolved (wrapped override)"
                    Logging.warning(
                        "RH [Integrity]: External script modified internal RH function(s): %s | Detected mod(s): %s. "
                            .. "Unofficial overrides may cause inaccurate load, speed limiting, or crop losses.",
                        table.concat(tamperedList, ", "),
                        culpritSummary
                    )
                end
                if isClient then
                    mgr._integrityPendingModal = true
                else
                    mgr._integrityWarned = true
                end
            end
        end

        if isInitialStage and not mgr._conflictWarned and RH_ModCompatibility.checkConflictingCombineMods then
            local hasConflict, conflictModName = RH_ModCompatibility.checkConflictingCombineMods()
            if hasConflict then
                local conflictLabel = (RH_ModCompatibility.formatModLabel and RH_ModCompatibility.formatModLabel(conflictModName))
                    or tostring(conflictModName)
                mgr._conflictModLabel = conflictLabel
                if not mgr._conflictLogged then
                    mgr._conflictLogged = true
                    Logging.warning(
                        "RH [Compatibility]: Conflicting combine physics controller detected (%s). "
                            .. "Running multiple combine load/speed controllers simultaneously may cause erratic speed limits or inaccurate telemetry. "
                            .. "Please keep only one enabled in this savegame.",
                        conflictLabel
                    )
                end
                if isClient then
                    mgr._conflictPendingModal = true
                else
                    mgr._conflictWarned = true
                end
            end
        end
    end

    if isClient and (mgr._integrityPendingModal or mgr._conflictPendingModal) then
        local isGuiVisible = g_gui and g_gui.getIsGuiVisible and g_gui:getIsGuiVisible()
        if not isGuiVisible then
            if mgr._integrityPendingModal then
                mgr._integrityPendingModal = false
                mgr._integrityWarned = true
                local details = nil
                if mgr._integrityCulprits ~= nil and #mgr._integrityCulprits > 0 then
                    local fmt = (g_i18n and g_i18n:hasText("rh_warn_detected_mod") and g_i18n:getText("rh_warn_detected_mod"))
                        or "Detected mod(s): %s"
                    details = string.format(fmt, table.concat(mgr._integrityCulprits, ", "))
                elseif mgr._integrityTamperedList ~= nil and #mgr._integrityTamperedList > 0 then
                    local fmt = (g_i18n and g_i18n:hasText("rh_warn_modified_functions") and g_i18n:getText("rh_warn_modified_functions"))
                        or "Modified function(s): %s"
                    details = string.format(fmt, table.concat(mgr._integrityTamperedList, ", "))
                end
                showWarningModal(
                    "rh_warn_external_physics_override",
                    "Warning: An external mod has modified internal Realistic Harvesting physics functions outside the official API. "
                        .. "This may cause inaccurate engine load, stuck speed limits, or incorrect crop losses. "
                        .. "Please disable unofficial third-party addons that patch this mod.",
                    details
                )
            elseif mgr._conflictPendingModal then
                mgr._conflictPendingModal = false
                mgr._conflictWarned = true
                local conflictDetails = nil
                if mgr._conflictModLabel ~= nil and mgr._conflictModLabel ~= "" then
                    local fmt = (g_i18n and g_i18n:hasText("rh_warn_detected_mod") and g_i18n:getText("rh_warn_detected_mod"))
                        or "Detected mod(s): %s"
                    conflictDetails = string.format(fmt, mgr._conflictModLabel)
                end
                showWarningModal(
                    "rh_warn_conflicting_combine_mod",
                    "Warning: Another combine realism or speed/load controller mod is loaded alongside Realistic Harvesting. "
                        .. "Running two combine physics controllers at the same time may cause conflicting speed limits, engine loads, and crop losses. "
                        .. "Please keep only one enabled in this savegame.",
                    conflictDetails
                )
            end
        end
    end
end

return RH_ModCompatibility
