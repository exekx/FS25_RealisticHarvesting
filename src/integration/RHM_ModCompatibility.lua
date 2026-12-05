-- ============================================================================
-- RHM_ModCompatibility.lua
-- Realistic Harvesting Mod - External Input & Overlay Compatibility Layer (FS25)
-- ============================================================================
-- Handles runtime compatibility and event mediation with auxiliary vehicle
-- interaction managers and mouse cursor overlays to ensure seamless UI priority.
-- ============================================================================

RHM_ModCompatibility = {}
RHM_ModCompatibility.isInitialized = false
RHM_ModCompatibility.isICHooked = false
RHM_ModCompatibility.isVMCHooked = false
RHM_ModCompatibility.hasExternalCloggingMod = false
RHM_ModCompatibility.externalCloggingModName = nil

local _integrityBaseline = nil
local _rhmModEnv = (type(getfenv) == "function") and getfenv(0) or nil
local _globalScopeEnv = (_rhmModEnv and rawget(_rhmModEnv, "_G")) or _G

function RHM_ModCompatibility.registerIntegrityBaseline(entries)
    if _integrityBaseline ~= nil or type(entries) ~= "table" then
        return
    end
    _integrityBaseline = entries
end

--- Formats a technical mod identifier into a user-friendly "Title (modName)" label when available.
---@param modName string|nil
---@return string|nil
function RHM_ModCompatibility.formatModLabel(modName)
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
    if type(env) ~= "table" or env == _rhmModEnv or env == _globalScopeEnv then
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

    if type(g_modIsLoaded) == "table" and _rhmModEnv ~= nil then
        for loadedModName, isLoaded in pairs(g_modIsLoaded) do
            if isLoaded == true and loadedModName ~= "FS25_RealisticHarvesting" and _rhmModEnv[loadedModName] == env then
                return tostring(loadedModName)
            end
        end
    end

    return nil
end

local function resolveDebugSourceMod(fn)
    if type(debug) ~= "table" or type(debug.getinfo) ~= "function" then
        return nil, nil
    end
    local info = debug.getinfo(fn, "S")
    if type(info) ~= "table" or type(info.source) ~= "string" or info.source == "" then
        return nil, nil
    end

    local src = info.source:gsub("^@", "")
    if src:sub(1, 6) == "dataS/" or src:sub(1, 1) == "=" then
        return nil, nil
    end

    if Utils ~= nil and type(Utils.getModNameAndBaseDirectory) == "function" then
        local parsedMod = Utils.getModNameAndBaseDirectory(src)
        if type(parsedMod) == "string" and parsedMod ~= "" and parsedMod ~= "FS25_RealisticHarvesting" then
            return parsedMod, src
        end
    end

    local dirMod = src:match("[/\\]mods[/\\]([^/\\]+)[/\\]")
    if type(dirMod) == "string" and dirMod ~= "" and dirMod ~= "FS25_RealisticHarvesting" then
        return dirMod, src
    end

    return nil, src
end

local function inspectCallableSource(targetFn, baselineFn, depth, visited)
    if type(targetFn) ~= "function" or targetFn == baselineFn or visited[targetFn] then
        return nil, nil
    end
    visited[targetFn] = true

    local fallbackSrc = nil
    if type(getfenv) == "function" then
        local envMod = extractModNameFromEnv(getfenv(targetFn))
        if envMod ~= nil then
            local _, src = resolveDebugSourceMod(targetFn)
            return envMod, src
        end
    end

    local dbgMod, dbgSrc = resolveDebugSourceMod(targetFn)
    if dbgMod ~= nil then
        return dbgMod, dbgSrc
    end
    if dbgSrc ~= nil then
        fallbackSrc = dbgSrc
    end

    -- Walk upvalues so wrapped hooks (e.g. Utils.overwrittenFunction) reveal the caller mod when debug.getupvalue exists.
    if depth < 4 and type(debug) == "table" and type(debug.getupvalue) == "function" then
        local idx = 1
        while true do
            local upName, upVal = debug.getupvalue(targetFn, idx)
            if upName == nil then
                break
            end
            if type(upVal) == "function" then
                local foundMod, foundSrc = inspectCallableSource(upVal, baselineFn, depth + 1, visited)
                if foundMod ~= nil then
                    return foundMod, foundSrc
                end
                if fallbackSrc == nil and foundSrc ~= nil then
                    fallbackSrc = foundSrc
                end
            end
            idx = idx + 1
        end
    end

    return nil, fallbackSrc
end

function RHM_ModCompatibility.checkRuntimeIntegrity()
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
            local modName, srcPath = inspectCallableSource(entry.tbl[entry.key], entry.fn, 0, {})
            local culpritLabel = modName and RHM_ModCompatibility.formatModLabel(modName) or nil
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
            local hasExtClog, extClogName = RHM_ModCompatibility.detectExternalCloggingMod()
            if hasExtClog and extClogName ~= nil then
                local label = RHM_ModCompatibility.formatModLabel(extClogName) or extClogName
                addCulprit(label)
            end
        end
        return true, modified, culprits
    end
    return false, nil, nil
end

--- Detects mutually exclusive combine physics and speed controller specializations loaded alongside RHM.
---@return boolean isConflicting
---@return string|nil conflictSource
function RHM_ModCompatibility.checkConflictingCombineMods()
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
function RHM_ModCompatibility.detectExternalCloggingMod()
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
                if not low:find("rhm", 1, true) and (low:find("clog", 1, true) or low:find("verstopf", 1, true)) then
                    return true, tostring(specName)
                end
            end
        end
    end

    return false, nil
end

function RHM_ModCompatibility.init()
    local extDetected, extModName = RHM_ModCompatibility.detectExternalCloggingMod()
    RHM_ModCompatibility.hasExternalCloggingMod = extDetected
    RHM_ModCompatibility.externalCloggingModName = extModName

    if RHM_ModCompatibility.isInitialized then
        return
    end

    RHM_ModCompatibility.hookInteractiveControl()
    RHM_ModCompatibility.hookVehicleMouseCursor()

    RHM_ModCompatibility.isInitialized = true
    rhm_log(string.format("RHM [Compat]: Compatibility layer initialized (externalClog=%s, name=%s).",
        tostring(RHM_ModCompatibility.hasExternalCloggingMod), tostring(RHM_ModCompatibility.externalCloggingModName)))
end

--- Hook interactive vehicle controller systems
function RHM_ModCompatibility.hookInteractiveControl()
    if RHM_ModCompatibility.isICHooked then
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

        RHM_ModCompatibility.isICHooked = true
        rhm_log("RHM [Compat]: Successfully hooked interactive vehicle controller.")
    end

    if InteractiveControlManager ~= nil and type(InteractiveControlManager.onActionEventExecute) == "function" then
        InteractiveControlManager.onActionEventExecute = Utils.overwrittenFunction(
            InteractiveControlManager.onActionEventExecute,
            function(self, superFunc, ...)
                if g_realisticHarvestManager and g_realisticHarvestManager.calibrationGUI and g_realisticHarvestManager.calibrationGUI.isOpen then
                    return
                end
                return superFunc(self, ...)
            end
        )
    end
end

--- Hook vehicle mouse cursor overlay
function RHM_ModCompatibility.hookVehicleMouseCursor()
    if RHM_ModCompatibility.isVMCHooked then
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

        RHM_ModCompatibility.isVMCHooked = true
        rhm_log("RHM [Compat]: Successfully hooked vehicle mouse cursor overlay.")
    end
end

--- Called immediately when RHM Calibration GUI opens
function RHM_ModCompatibility.onCalibrationGUIOpened()
    -- Ensure hooks are in place (in case auxiliary scripts loaded late)
    RHM_ModCompatibility.hookInteractiveControl()
    RHM_ModCompatibility.hookVehicleMouseCursor()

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

--- Called immediately when RHM Calibration GUI closes
function RHM_ModCompatibility.onCalibrationGUIClosed()
    -- State resumes automatically on the next frame as calibrationGUI.isOpen is now false.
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
function RHM_ModCompatibility.isExternalHudBlockingMouse(posX, posY, vehicle)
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

return RHM_ModCompatibility
