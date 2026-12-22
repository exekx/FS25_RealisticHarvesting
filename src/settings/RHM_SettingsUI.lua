-- EN: Shared callback table. ONE function handles ALL options, keyed by menuOption.id.
-- UA: Спільна таблиця callbacks. ОДНА функція обробляє ВСІ опції, ключ — menuOption.id.
RHMSettingsUI = {}
RHMSettingsUI.controls = {}
RHMSettingsUI.callbacks = {}
RHMSettingsUI._onChangeFns = {}   -- per-option lambdas, dispatched from shared callback
RHMSettingsUI.injected = false
RHMSettingsUI._injectedSettingsPage = nil

local function getLiveSettings()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings) or RHMSettingsUI._settings
end

function RHMSettingsUI.onMissionUnload()
    RHMSettingsUI._settings = nil
    if g_inGameMenu == nil then
        RHMSettingsUI.injected = false
        RHMSettingsUI._injectedSettingsPage = nil
    end
end

-- EN: Shared option changed callback.
--     FS25 calls: target.rhmOnOptionChanged(target, state, menuOption)
-- UA: Спільний callback зміни опції.
function RHMSettingsUI.callbacks.rhmOnOptionChanged(self, state, menuOption)
    rhm_log("RHM [UI]: RHM: rhmOnOptionChanged id=" .. tostring(menuOption and menuOption.id) .. " state=" .. tostring(state))
    if menuOption and menuOption.id then
        local fn = RHMSettingsUI._onChangeFns[menuOption.id]
        if fn then fn(state) end
    end
end

local function updateFocusIds(element)
    if not element then return end
    element.focusId = FocusManager:serveAutoFocusId()
    for _, child in pairs(element.elements) do
        updateFocusIds(child)
    end
end

-- EN: Creates a multi-option row cloned from multiVolumeVoiceBox.
-- UA: Створює рядок multi-option клонований з multiVolumeVoiceBox.
local function addMultiRow(settingsPage, targetLayout, id, titleKey, tooltipKey, options, state, onChangeFn)
    local originalBox = settingsPage.multiVolumeVoiceBox
    if not originalBox then
        Logging.warning("RHM: multiVolumeVoiceBox not found, skipping: " .. id)
        return nil
    end

    targetLayout = targetLayout or settingsPage.gameSettingsLayout
    if not targetLayout then
        Logging.error("RHM: targetLayout not found for setting: " .. tostring(id))
        return nil
    end

    local box = originalBox:clone(targetLayout)
    box.id = "rhm_" .. id .. "_box"

    local opt = box.elements and box.elements[1]
    if not opt then
        Logging.error("RHM: box has no opt element for: " .. id)
        return nil
    end

    -- EN: Use the SAME callback name for ALL options, with opt.id used to dispatch.
    -- UA: Використовуємо ОДНЕ ім'я callback для ВСІХ опцій, opt.id використовується для диспетчеризації.
    opt.id = "rhm_" .. id
    opt.target = RHMSettingsUI.callbacks
    opt:setCallback("onClickCallback", "rhmOnOptionChanged")
    opt:setDisabled(false)

    -- EN: Store the per-option lambda so the shared callback can dispatch to it.
    RHMSettingsUI._onChangeFns["rhm_" .. id] = function(s) if onChangeFn then onChangeFn(s) end end

    local toolTip = opt.elements and opt.elements[1]
    if toolTip and toolTip.setText then
        toolTip:setText(g_i18n:hasText(tooltipKey) and g_i18n:getText(tooltipKey) or "")
    end

    local label = box.elements[2]
    if label and label.setText then
        label:setText(g_i18n:hasText(titleKey) and g_i18n:getText(titleKey) or titleKey)
    end

    opt:setTexts(options)
    opt:setState(state or 1)

    RHMSettingsUI.controls[id] = opt
    updateFocusIds(box)
    table.insert(settingsPage.controlsList, box)
    return opt
end

-- EN: Creates a binary (on/off) option row. Internally uses a multi-option with 2 values.
-- UA: Створює бінарний (вкл/викл) рядок. Всередині використовує multi-option з 2 значеннями.
local function addBinaryRow(settingsPage, targetLayout, id, titleKey, tooltipKey, currentState, onChangeFn)
    local offText = g_i18n:hasText("ui_off") and g_i18n:getText("ui_off") or "Off"
    local onText  = g_i18n:hasText("ui_on")  and g_i18n:getText("ui_on")  or "On"
    local state = currentState and 2 or 1
    local opt = addMultiRow(settingsPage, targetLayout, id, titleKey, tooltipKey, {offText, onText}, state, function(s)
        if onChangeFn then onChangeFn(s == 2) end
    end)
    return opt
end

-- EN: Creates a section header in the gameSettingsLayout, cloning an existing sectionHeader element.
--     Falls back to creating a TextElement with the correct profile if none is found.
-- UA: Створює заголовок секції в gameSettingsLayout, клонуючи існуючий sectionHeader.
local function addSection(settingsPage, titleKey, targetLayout)
    local layout = targetLayout or settingsPage.gameSettingsLayout
    local sectionTitle = nil

    for _, elem in ipairs(layout.elements) do
        if elem.name == "sectionHeader" then
            sectionTitle = elem:clone(layout)
            break
        end
    end

    if sectionTitle then
        sectionTitle:setText(g_i18n:hasText(titleKey) and g_i18n:getText(titleKey) or titleKey)
    else
        sectionTitle = TextElement.new()
        sectionTitle:applyProfile("fs25_settingsSectionHeader", true)
        sectionTitle:setText(g_i18n:hasText(titleKey) and g_i18n:getText(titleKey) or titleKey)
        sectionTitle.name = "sectionHeader"
        layout:addElement(sectionTitle)
    end

    sectionTitle.focusId = FocusManager:serveAutoFocusId()
    table.insert(settingsPage.controlsList, sectionTitle)
    return sectionTitle
end

-- EN: Main injection function. Called once from onMissionLoaded
-- UA: Головна функція ін'єкції. Викликається один раз з onMissionLoaded.
function RHMSettingsUI.inject(settings)
    RHMSettingsUI._settings = settings

    local inGameMenu = (g_gui and g_gui.screenControllers and g_gui.screenControllers[InGameMenu]) or g_inGameMenu
    if not inGameMenu then
        return
    end

    local settingsPage = inGameMenu.pageSettings
    if not settingsPage then
        return
    end

    if RHMSettingsUI.injected and RHMSettingsUI._injectedSettingsPage == settingsPage then
        return
    end
    RHMSettingsUI.injected = false
    RHMSettingsUI._injectedSettingsPage = nil

    local gameLayout = settingsPage.gameSettingsLayout
    if not gameLayout then
        return
    end

    -- EN: CRITICAL – target object's name must match settingsPage.name so FocusManager registers our controls.
    -- UA: КРИТИЧНО – ім'я цільового об'єкту повинно відповідати settingsPage.name щоб FocusManager реєструвала наші елементи.
    RHMSettingsUI.callbacks.name = settingsPage.name

    local isAdmin = settings:canChangeServerSettings()

    -- EN: Target layouts (where options are injected in FS25 settings UI).
    -- UA: куди саме вставляти наші рядки в UI налаштувань.
    local generalLayout = settingsPage.generalSettingsLayout or settingsPage.generalLayout or gameLayout
    if not generalLayout then
        Logging.warning("RHM: generalSettingsLayout not found; using gameSettingsLayout as fallback.")
        generalLayout = gameLayout
    end

    -- === GAME SETTINGS SECTION 1: Physics & Speed ===
    addSection(settingsPage, "rhm_section_physics_speed", gameLayout)

    local diffOptions = {
        g_i18n:hasText("rhm_diff_1") and g_i18n:getText("rhm_diff_1") or "1",
        g_i18n:hasText("rhm_diff_2") and g_i18n:getText("rhm_diff_2") or "2",
        g_i18n:hasText("rhm_diff_3") and g_i18n:getText("rhm_diff_3") or "3",
    }

    local motorOpt = addMultiRow(settingsPage, gameLayout, "diff_motor", "rhm_difficulty_motor", "rhm_difficulty_motor_long",
        diffOptions, settings.difficultyMotor,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.difficultyMotor = val
            s:saveAndSync("difficultyMotor")
        end)
    RHMSettingsUI.difficultyMotorOption = motorOpt

    local speedOpt = addBinaryRow(settingsPage, gameLayout, "speedlimit", "rhm_speedlimit_short", "rhm_speedlimit_long",
        settings.enableSpeedLimit,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableSpeedLimit = val
            s:saveAndSync("enableSpeedLimit")
            RHMSettingsUI.refreshUI(s)
        end)
    RHMSettingsUI.speedLimitOption = speedOpt

    local govModeOptions = {
        g_i18n:hasText("rhm_speed_governor_predictive") and g_i18n:getText("rhm_speed_governor_predictive") or "Predictive PI",
        g_i18n:hasText("rhm_speed_governor_tier_based") and g_i18n:getText("rhm_speed_governor_tier_based") or "Tier-Based",
        g_i18n:hasText("rhm_speed_governor_classic") and g_i18n:getText("rhm_speed_governor_classic") or "Classic",
    }
    local govModeOpt = addMultiRow(settingsPage, gameLayout, "speed_governor_mode", "rhm_speed_governor_mode_short", "rhm_speed_governor_mode_long",
        govModeOptions, settings.speedGovernorMode or 1,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.speedGovernorMode = val
            s:saveAndSync("speedGovernorMode")
        end)
    RHMSettingsUI.speedGovernorModeOption = govModeOpt

    local unloadingLoadOpt = addBinaryRow(settingsPage, gameLayout, "unloading_load", "rhm_unloading_load_short", "rhm_unloading_load_long",
        settings.enableUnloadingLoad ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableUnloadingLoad = val
            s:saveAndSync("enableUnloadingLoad")
        end)
    RHMSettingsUI.unloadingLoadOption = unloadingLoadOpt

    local cropLossOpt = addBinaryRow(settingsPage, gameLayout, "croploss", "rhm_croploss_short", "rhm_croploss_long",
        settings.enableCropLoss,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableCropLoss = val
            s:saveAndSync("enableCropLoss")
            RHMSettingsUI.refreshUI(s)
        end)
    RHMSettingsUI.cropLossOption = cropLossOpt

    local lossOpt = addMultiRow(settingsPage, gameLayout, "diff_loss", "rhm_difficulty_loss", "rhm_difficulty_loss_long",
        diffOptions, settings.difficultyLoss,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.difficultyLoss = val
            s:saveAndSync("difficultyLoss")
        end)
    RHMSettingsUI.difficultyLossOption = lossOpt

    local qualityModeOptions = {
        g_i18n:hasText("rhm_grain_quality_off") and g_i18n:getText("rhm_grain_quality_off") or "Off",
        g_i18n:hasText("rhm_grain_quality_analytics") and g_i18n:getText("rhm_grain_quality_analytics") or "Analytics Only",
        g_i18n:hasText("rhm_grain_quality_full") and g_i18n:getText("rhm_grain_quality_full") or "Full (Pricing)",
    }
    local qualityModeOpt = addMultiRow(settingsPage, gameLayout, "grain_quality_mode", "rhm_grain_quality_mode_short", "rhm_grain_quality_mode_long",
        qualityModeOptions, settings.grainQualityMode or 3,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.grainQualityMode = val
            s:saveAndSync("grainQualityMode")
        end)
    RHMSettingsUI.grainQualityModeOption = qualityModeOpt

    -- === GAME SETTINGS SECTION 2: Environment & Field Factors ===
    addSection(settingsPage, "rhm_section_environment", gameLayout)

    local moistureEnableOpt = addBinaryRow(settingsPage, gameLayout, "moisture_enable", "rhm_moisture_enable_short", "rhm_moisture_enable_long",
        settings.enableMoisture,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableMoisture = val
            s:saveAndSync("enableMoisture")
            RHMSettingsUI.refreshUI(s)
        end)
    RHMSettingsUI.moistureEnableOption = moistureEnableOpt

    local moistureSourceOptions = {
        g_i18n:hasText("rhm_moisture_source_native") and g_i18n:getText("rhm_moisture_source_native") or "Built-in (RHM)",
        g_i18n:hasText("rhm_moisture_source_external") and g_i18n:getText("rhm_moisture_source_external") or "External Sync",
    }
    local moistureSourceOpt = addMultiRow(settingsPage, gameLayout, "moisture_source", "rhm_moisture_source_title", "rhm_moisture_source_desc",
        moistureSourceOptions, (settings.moistureSource == 2) and 2 or 1,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.moistureSource = val
            s:saveAndSync("moistureSource")
        end)
    RHMSettingsUI.moistureSourceOption = moistureSourceOpt

    local weedLoadOpt = addBinaryRow(settingsPage, gameLayout, "weed_load", "rhm_weedload_short", "rhm_weedload_long",
        settings.enableWeedLoad ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableWeedLoad = val
            s:saveAndSync("enableWeedLoad")
            RHMSettingsUI.refreshUI(s)
        end)
    RHMSettingsUI.weedLoadOption = weedLoadOpt

    local weedSlowdownOpt = addBinaryRow(settingsPage, gameLayout, "weed_slowdown", "rhm_setting_weed_slowdown_title", "rhm_setting_weed_slowdown_desc",
        settings.enableWeedSlowdown ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableWeedSlowdown = val
            s:saveAndSync("enableWeedSlowdown")
        end)
    RHMSettingsUI.weedSlowdownOption = weedSlowdownOpt

    local slopeLossOpt = addBinaryRow(settingsPage, gameLayout, "slope_loss", "rhm_slopeloss_short", "rhm_slopeloss_long",
        settings.enableSlopeLoss ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableSlopeLoss = val
            s:saveAndSync("enableSlopeLoss")
        end)
    RHMSettingsUI.slopeLossOption = slopeLossOpt

    local wearLossOpt = addBinaryRow(settingsPage, gameLayout, "wear_loss", "rhm_setting_wear_loss_short", "rhm_setting_wear_loss_long",
        settings.enableWearLoss ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableWearLoss = val
            s:saveAndSync("enableWearLoss")
        end)
    RHMSettingsUI.wearLossOption = wearLossOpt

    -- === GAME SETTINGS SECTION 3: Clogging ===
    addSection(settingsPage, "rhm_section_clogging", gameLayout)

    local clogModeOptions = {
        g_i18n:hasText("rhm_clog_mode_off") and g_i18n:getText("rhm_clog_mode_off") or "Off",
        g_i18n:hasText("rhm_clog_mode_reverse") and g_i18n:getText("rhm_clog_mode_reverse") or "Reverse Only",
        g_i18n:hasText("rhm_clog_mode_realistic") and g_i18n:getText("rhm_clog_mode_realistic") or "Realistic (Reverse + On-Foot)",
    }
    local clogModeOpt = addMultiRow(settingsPage, gameLayout, "clog_mode", "rhm_setting_clog_mode_title", "rhm_setting_clog_mode_desc",
        clogModeOptions, settings.cloggingMode or 2,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.cloggingMode = val
            s:saveAndSync("cloggingMode")
            RHMSettingsUI.refreshUI(s)
        end)
    RHMSettingsUI.cloggingModeOption = clogModeOpt

    local clogSensOptions = {
        g_i18n:hasText("rhm_clog_sens_low") and g_i18n:getText("rhm_clog_sens_low") or "Low (0.6x)",
        g_i18n:hasText("rhm_clog_sens_std") and g_i18n:getText("rhm_clog_sens_std") or "Standard (1.0x)",
        g_i18n:hasText("rhm_clog_sens_high") and g_i18n:getText("rhm_clog_sens_high") or "High (1.5x)",
    }
    local clogSensOpt = addMultiRow(settingsPage, gameLayout, "clog_sens", "rhm_setting_clog_sens_title", "rhm_setting_clog_sens_desc",
        clogSensOptions, settings.clogSensitivity or 2,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.clogSensitivity = val
            s:saveAndSync("clogSensitivity")
        end)
    RHMSettingsUI.clogSensitivityOption = clogSensOpt

    local clogFactorsOptions = {
        g_i18n:hasText("rhm_clog_factors_overload") and g_i18n:getText("rhm_clog_factors_overload") or "Overload Only",
        g_i18n:hasText("rhm_clog_factors_all") and g_i18n:getText("rhm_clog_factors_all") or "All (Load + Moisture & Weeds)",
    }
    local clogFactorsOpt = addMultiRow(settingsPage, gameLayout, "clog_factors", "rhm_setting_clog_factors_title", "rhm_setting_clog_factors_desc",
        clogFactorsOptions, settings.clogFactors or 2,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.clogFactors = val
            s:saveAndSync("clogFactors")
        end)
    RHMSettingsUI.clogFactorsOption = clogFactorsOpt

    local clogSlowdownOpt = addBinaryRow(settingsPage, gameLayout, "clog_slowdown", "rhm_setting_clog_slowdown_title", "rhm_setting_clog_slowdown_desc",
        settings.clogAutoSlowdown ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.clogAutoSlowdown = val
            s:saveAndSync("clogAutoSlowdown")
        end)
    RHMSettingsUI.clogAutoSlowdownOption = clogSlowdownOpt

    -- === GAME SETTINGS SECTION 4: Controls, AI & Trip ===
    addSection(settingsPage, "rhm_section_controls_ai", gameLayout)

    local tierProgOptions = {
        g_i18n:hasText("rhm_setting_tier_prog_realistic") and g_i18n:getText("rhm_setting_tier_prog_realistic") or "Realistic Progression",
        g_i18n:hasText("rhm_setting_tier_prog_free") and g_i18n:getText("rhm_setting_tier_prog_free") or "Free Telemetry",
    }
    local tierProgOpt = addMultiRow(settingsPage, gameLayout, "tier_progression_mode", "rhm_setting_tier_prog_title", "rhm_setting_tier_prog_desc",
        tierProgOptions, (settings.tierProgressionMode == 2) and 2 or 1,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.tierProgressionMode = val
            s:saveAndSync("tierProgressionMode")
            if g_realisticHarvestManager and g_realisticHarvestManager.hud then
                g_realisticHarvestManager.hud.cachedCells = nil
            end
        end)
    RHMSettingsUI.tierProgressionModeOption = tierProgOpt

    local aiTuningOptions = {
        g_i18n:hasText("rhm_setting_ai_tuning_keep") and g_i18n:getText("rhm_setting_ai_tuning_keep") or "Keep Player Settings",
        g_i18n:hasText("rhm_setting_ai_tuning_auto") and g_i18n:getText("rhm_setting_ai_tuning_auto") or "Always Auto-Tune",
        g_i18n:hasText("rhm_setting_ai_tuning_disabled") and g_i18n:getText("rhm_setting_ai_tuning_disabled") or "Disabled",
    }
    local aiTuningOpt = addMultiRow(settingsPage, gameLayout, "ai_tuning", "rhm_setting_ai_tuning", "rhm_setting_ai_tuning_long",
        aiTuningOptions, settings.aiHelperTuning or 1,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.aiHelperTuning = val
            s:saveAndSync("aiHelperTuning")
        end)
    RHMSettingsUI.aiTuningOption = aiTuningOpt

    local indepLaunchOpt = addBinaryRow(settingsPage, gameLayout, "indep_launch", "rhm_indep_launch_short", "rhm_indep_launch_long",
        settings.enableIndependentLaunch ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableIndependentLaunch = val
            s:saveAndSync("enableIndependentLaunch")
        end)
    RHMSettingsUI.independentLaunchOption = indepLaunchOpt

    local autoResetOptions = {
        g_i18n:hasText("rhm_setting_autoreset_smart") and g_i18n:getText("rhm_setting_autoreset_smart") or "Smart (Field/Crop)",
        g_i18n:hasText("rhm_setting_autoreset_crop") and g_i18n:getText("rhm_setting_autoreset_crop") or "Crop Change Only",
        g_i18n:hasText("rhm_setting_autoreset_disabled") and g_i18n:getText("rhm_setting_autoreset_disabled") or "Disabled (Manual)",
    }
    local autoResetOpt = addMultiRow(settingsPage, gameLayout, "autoreset_mode", "rhm_setting_autoreset_title", "rhm_setting_autoreset_desc",
        autoResetOptions, settings.autoResetTripMode or 1,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.autoResetTripMode = val
            s:saveAndSync("autoResetTripMode")
        end)
    RHMSettingsUI.autoResetOption = autoResetOpt

    -- === GENERAL SETTINGS SECTION 1: HUD & Visuals ===
    addSection(settingsPage, "rhm_section_visuals", generalLayout)

    RHMSettingsUI.hudOption = addBinaryRow(settingsPage, generalLayout, "show_hud", "rhm_hud_short", "rhm_hud_long",
        settings.showHUD, function(val)
            local s = getLiveSettings()
            if not s then return end
            s.showHUD = val
            s:save()
            RHMSettingsUI.refreshUI(s)
        end)

    local hudStyleOptions = {
        g_i18n:hasText("rhm_hud_style_compact") and g_i18n:getText("rhm_hud_style_compact") or "Compact (4 Cells)",
        g_i18n:hasText("rhm_hud_style_expanded") and g_i18n:getText("rhm_hud_style_expanded") or "Yield Monitor (8 Cells)",
    }
    RHMSettingsUI.hudStyleOption = addMultiRow(settingsPage, generalLayout, "hud_style", "rhm_hud_style_title", "rhm_hud_style_desc",
        hudStyleOptions, settings.hudStyle or 2,
        function(val)
            local s = getLiveSettings()
            if not s then return end
            s.hudStyle = val
            s:save()
            if g_realisticHarvestManager and g_realisticHarvestManager.hud and g_realisticHarvestManager.hud.updateLayout then
                g_realisticHarvestManager.hud:updateLayout()
            end
        end)

    local hudLayoutOptions = {
        g_i18n:hasText("rhm_hud_layout_oem") and g_i18n:getText("rhm_hud_layout_oem") or "OEM Modern (Inline)",
        g_i18n:hasText("rhm_hud_layout_card") and g_i18n:getText("rhm_hud_layout_card") or "Precision Card (Header Top)",
    }
    RHMSettingsUI.hudLayoutOption = addMultiRow(settingsPage, generalLayout, "hud_layout", "rhm_hud_layout_title", "rhm_hud_layout_desc",
        hudLayoutOptions, (settings.hudLayout == 2) and 2 or 1,
        function(val)
            local s = getLiveSettings()
            if not s then return end
            s:setHudLayout(val)
        end)

    local termStyleOptions = {
        g_i18n:hasText("rhm_terminal_style_classic") and g_i18n:getText("rhm_terminal_style_classic") or "Classic Tablet",
        g_i18n:hasText("rhm_terminal_style_oem") and g_i18n:getText("rhm_terminal_style_oem") or "OEM Terminal (4 Tabs)",
    }
    RHMSettingsUI.terminalStyleOption = addMultiRow(settingsPage, generalLayout, "terminal_style", "rhm_terminal_style_title", "rhm_terminal_style_desc",
        termStyleOptions, (settings.terminalStyle == 1) and 1 or 2,
        function(val)
            local s = getLiveSettings()
            if not s then return end
            s:setTerminalStyle(val)
        end)

    RHMSettingsUI.loadOption = addBinaryRow(settingsPage, generalLayout, "show_load", "rhm_show_load_short", "rhm_show_load_long",
        settings.showLoad, function(val) local s = getLiveSettings(); if s then s.showLoad = val; s:save() end end)

    RHMSettingsUI.speedDisplayOption = addBinaryRow(settingsPage, generalLayout, "show_speed", "rhm_show_speed_short", "rhm_show_speed_long",
        settings.showSpeed, function(val) local s = getLiveSettings(); if s then s.showSpeed = val; s:save() end end)

    RHMSettingsUI.cropLossVisOption = addBinaryRow(settingsPage, generalLayout, "show_croploss", "rhm_show_croploss_short", "rhm_show_croploss_long",
        settings.showCropLoss, function(val) local s = getLiveSettings(); if s then s.showCropLoss = val; s:save() end end)

    RHMSettingsUI.moistureVisOption = addBinaryRow(settingsPage, generalLayout, "show_moisture", "rhm_show_moisture_short", "rhm_show_moisture_long",
        settings.showMoisture, function(val) local s = getLiveSettings(); if s then s.showMoisture = val; s:save() end end)

    RHMSettingsUI.yieldOption = addBinaryRow(settingsPage, generalLayout, "show_yield", "rhm_show_yield_short", "rhm_show_yield_long",
        settings.showYield, function(val) local s = getLiveSettings(); if s then s.showYield = val; s:save() end end)

    RHMSettingsUI.prodOption = addBinaryRow(settingsPage, generalLayout, "show_prod", "rhm_show_productivity_short", "rhm_show_productivity_long",
        settings.showProductivity, function(val) local s = getLiveSettings(); if s then s.showProductivity = val; s:save() end end)

    -- === GENERAL SETTINGS SECTION 2: Units & Hints ===
    addSection(settingsPage, "rhm_section_units_hints", generalLayout)

    local unitOptions = {
        g_i18n:hasText("rhm_unit_metric")   and g_i18n:getText("rhm_unit_metric")   or "Metric",
        g_i18n:hasText("rhm_unit_imperial") and g_i18n:getText("rhm_unit_imperial") or "Imperial",
        g_i18n:hasText("rhm_unit_bushels")  and g_i18n:getText("rhm_unit_bushels")  or "Bushels",
    }
    RHMSettingsUI.unitOption = addMultiRow(settingsPage, generalLayout, "units", "rhm_units_short", "rhm_units_long",
        unitOptions, settings.unitSystem,
        function(val) local s = getLiveSettings(); if s then s.unitSystem = val; s:save() end end)

    RHMSettingsUI.tutorialsOption = addBinaryRow(settingsPage, generalLayout, "enable_tutorials", "rhm_setting_enableTutorials", "rhm_setting_enableTutorials_long",
        settings.enableTutorials, function(val) local s = getLiveSettings(); if s then s.enableTutorials = val; s:save() end end)

    -- === GENERAL SETTINGS SECTION 3: Audio ===
    addSection(settingsPage, "rhm_section_audio", generalLayout)

    local alarmModeOptions = {
        g_i18n:hasText("rhm_alarm_mode_smart") and g_i18n:getText("rhm_alarm_mode_smart") or "Smart (3 Beeps)",
        g_i18n:hasText("rhm_alarm_mode_continuous") and g_i18n:getText("rhm_alarm_mode_continuous") or "Continuous",
        g_i18n:hasText("rhm_alarm_mode_off") and g_i18n:getText("rhm_alarm_mode_off") or "Off"
    }
    local currentAlarmMode = settings.alarmMode or (settings.enableAlarmSound == false and 3 or 1)
    if currentAlarmMode < 1 or currentAlarmMode > 3 then currentAlarmMode = 1 end

    RHMSettingsUI.alarmSoundOption = addMultiRow(settingsPage, generalLayout, "alarm_sounds", "rhm_alarm_sounds_short", "rhm_alarm_sounds_long",
        alarmModeOptions, currentAlarmMode,
        function(idx)
            local s = getLiveSettings()
            if not s then return end
            s.alarmMode = idx
            s.enableAlarmSound = (idx ~= 3)
            s:save()
        end)

    local volumeOptions = {"0%", "10%", "20%", "30%", "40%", "50%", "60%", "70%", "80%", "90%", "100%"}
    local volumeValues = {0.00, 0.10, 0.20, 0.30, 0.40, 0.50, 0.60, 0.70, 0.80, 0.90, 1.00}
    local currentVolIndex = 11
    if settings.soundVolume ~= nil then
        local clamped = math.min(1.0, math.max(0.0, tonumber(settings.soundVolume) or 1.0))
        for idx, val in ipairs(volumeValues) do
            if math.abs(clamped - val) < 0.05 then
                currentVolIndex = idx
                break
            end
        end
    end

    RHMSettingsUI.soundVolumeOption = addMultiRow(settingsPage, generalLayout, "sound_volume", "rhm_sound_volume_short", "rhm_sound_volume_long",
        volumeOptions, currentVolIndex,
        function(idx)
            local s = getLiveSettings()
            if not s then return end
            s.soundVolume = volumeValues[idx] or 1.0
            s:save()

            -- EN: Play audio preview beep so player immediately hears the volume level
            -- UA: Програємо тестовий біп, щоб гравець одразу почув рівень гучності
            if s.soundVolume > 0.01 and rhm_Combine and rhm_Combine.playAlarmSample then
                local vehicle = (g_localPlayer and g_localPlayer.getCurrentVehicle and g_localPlayer:getCurrentVehicle())
                    or (g_currentMission and g_currentMission.controlledVehicle)
                if not (vehicle and vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine.samples and vehicle.spec_rhm_Combine.samples.overloadAlarm) then
                    local vehicles = (g_currentMission and g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles)
                        or (g_currentMission and g_currentMission.vehicles)
                    if vehicles then
                        for _, v in ipairs(vehicles) do
                            if v.spec_rhm_Combine and v.spec_rhm_Combine.samples and v.spec_rhm_Combine.samples.overloadAlarm then
                                vehicle = v
                                break
                            end
                        end
                    end
                end
                if vehicle and vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine.samples and vehicle.spec_rhm_Combine.samples.overloadAlarm then
                    local sample = vehicle.spec_rhm_Combine.samples.overloadAlarm
                    local prevGroup = sample.audioGroup
                    sample.audioGroup = AudioGroup.GUI or prevGroup
                    rhm_Combine.playAlarmSample(vehicle, vehicle.spec_rhm_Combine, s.soundVolume)
                    sample.audioGroup = prevGroup
                end
            end
        end)

    RHMSettingsUI.injected = true
    RHMSettingsUI._injectedSettingsPage = settingsPage
    RHMSettingsUI._settings = settings
    RHMSettingsUI.refreshUI(settings)

    if settingsPage.gameSettingsLayout then
        settingsPage.gameSettingsLayout:invalidateLayout()
    end
    if generalLayout and generalLayout ~= settingsPage.gameSettingsLayout and generalLayout.invalidateLayout then
        generalLayout:invalidateLayout()
    end

    rhm_log("RHM [UI]: RHM: Settings injected successfully")
end

-- EN: Refreshes all controls to reflect the current settings state (called on menu open & parent toggle).
-- UA: Оновлює всі елементи відповідно до поточного стану налаштувань (викликається при відкритті меню та зміні залежних опцій).
function RHMSettingsUI.refreshUI(settings)
    if not RHMSettingsUI.injected then return end
    settings = settings or RHMSettingsUI._settings
    if not settings then return end

    local isAdmin = settings:canChangeServerSettings()

    local function setOpt(opt, state, disabled)
        if opt and opt.setState then opt:setState(state) end
        if opt and opt.setDisabled then opt:setDisabled(disabled == true) end
    end

    local speedOn = (settings.enableSpeedLimit == true)
    local lossOn = (settings.enableCropLoss == true)
    local moistOn = (settings.enableMoisture == true)
    local weedOn = (settings.enableWeedLoad ~= false)
    local clogOn = ((settings.cloggingMode or 2) ~= 1)
    local hudOn = (settings.showHUD == true)

    -- Game Settings: Physics & Speed
    setOpt(RHMSettingsUI.difficultyMotorOption,   settings.difficultyMotor, not isAdmin)
    setOpt(RHMSettingsUI.speedLimitOption,        speedOn and 2 or 1, not isAdmin)
    setOpt(RHMSettingsUI.speedGovernorModeOption, settings.speedGovernorMode or 1, (not isAdmin) or (not speedOn))
    setOpt(RHMSettingsUI.unloadingLoadOption,     (settings.enableUnloadingLoad ~= false) and 2 or 1, not isAdmin)
    setOpt(RHMSettingsUI.cropLossOption,          lossOn and 2 or 1, not isAdmin)
    setOpt(RHMSettingsUI.difficultyLossOption,    settings.difficultyLoss, (not isAdmin) or (not lossOn))
    setOpt(RHMSettingsUI.grainQualityModeOption,  settings.grainQualityMode or 3, not isAdmin)

    -- Game Settings: Environment & Field
    setOpt(RHMSettingsUI.moistureEnableOption,    moistOn and 2 or 1, not isAdmin)
    setOpt(RHMSettingsUI.moistureSourceOption,    (settings.moistureSource == 2) and 2 or 1, (not isAdmin) or (not moistOn))
    setOpt(RHMSettingsUI.weedLoadOption,          weedOn and 2 or 1, not isAdmin)
    setOpt(RHMSettingsUI.weedSlowdownOption,      (settings.enableWeedSlowdown ~= false) and 2 or 1, (not isAdmin) or (not weedOn))
    setOpt(RHMSettingsUI.slopeLossOption,         (settings.enableSlopeLoss ~= false) and 2 or 1, not isAdmin)
    setOpt(RHMSettingsUI.wearLossOption,          (settings.enableWearLoss ~= false) and 2 or 1, not isAdmin)

    -- Game Settings: Clogging
    setOpt(RHMSettingsUI.cloggingModeOption,      settings.cloggingMode or 2, not isAdmin)
    setOpt(RHMSettingsUI.clogSensitivityOption,   settings.clogSensitivity or 2, (not isAdmin) or (not clogOn))
    setOpt(RHMSettingsUI.clogFactorsOption,       settings.clogFactors or 2, (not isAdmin) or (not clogOn))
    setOpt(RHMSettingsUI.clogAutoSlowdownOption,  (settings.clogAutoSlowdown ~= false) and 2 or 1, (not isAdmin) or (not clogOn))

    -- Game Settings: Controls, AI & Trip
    setOpt(RHMSettingsUI.tierProgressionModeOption, (settings.tierProgressionMode == 2) and 2 or 1, not isAdmin)
    setOpt(RHMSettingsUI.aiTuningOption,          settings.aiHelperTuning or 1, not isAdmin)
    setOpt(RHMSettingsUI.independentLaunchOption, (settings.enableIndependentLaunch ~= false) and 2 or 1, not isAdmin)
    setOpt(RHMSettingsUI.autoResetOption,         settings.autoResetTripMode or 1, not isAdmin)

    -- General Settings: HUD & Visuals
    setOpt(RHMSettingsUI.hudOption,               hudOn and 2 or 1, false)
    setOpt(RHMSettingsUI.hudStyleOption,          settings.hudStyle or 2, not hudOn)
    setOpt(RHMSettingsUI.hudLayoutOption,         (settings.hudLayout == 2) and 2 or 1, not hudOn)
    setOpt(RHMSettingsUI.terminalStyleOption,     (settings.terminalStyle == 1) and 1 or 2, false)
    setOpt(RHMSettingsUI.loadOption,              settings.showLoad and 2 or 1, not hudOn)
    setOpt(RHMSettingsUI.speedDisplayOption,      settings.showSpeed and 2 or 1, not hudOn)
    setOpt(RHMSettingsUI.cropLossVisOption,       settings.showCropLoss and 2 or 1, not hudOn)
    setOpt(RHMSettingsUI.moistureVisOption,       settings.showMoisture and 2 or 1, not hudOn)
    setOpt(RHMSettingsUI.yieldOption,             settings.showYield and 2 or 1, not hudOn)
    setOpt(RHMSettingsUI.prodOption,              settings.showProductivity and 2 or 1, not hudOn)

    -- General Settings: Units & Hints
    setOpt(RHMSettingsUI.unitOption,              settings.unitSystem, false)
    setOpt(RHMSettingsUI.tutorialsOption,         (settings.enableTutorials ~= false) and 2 or 1, false)

    -- General Settings: Audio
    local currentAlarmMode = settings.alarmMode or (settings.enableAlarmSound == false and 3 or 1)
    if currentAlarmMode < 1 or currentAlarmMode > 3 then currentAlarmMode = 1 end
    setOpt(RHMSettingsUI.alarmSoundOption, currentAlarmMode, false)
    local volIdx = 11
    local volumeValues = {0.00, 0.10, 0.20, 0.30, 0.40, 0.50, 0.60, 0.70, 0.80, 0.90, 1.00}
    if settings.soundVolume ~= nil then
        local clamped = math.min(1.0, math.max(0.0, tonumber(settings.soundVolume) or 1.0))
        for idx, val in ipairs(volumeValues) do
            if math.abs(clamped - val) < 0.05 then
                volIdx = idx
                break
            end
        end
    end
    setOpt(RHMSettingsUI.soundVolumeOption, volIdx, false)
end

-- EN: Adds a "Reset" footer button to the settings page (called on updateButtons).
-- UA: Додає кнопку "Скинути" у футер сторінки налаштувань (викликається на updateButtons).
function RHMSettingsUI.ensureResetButton(settingsFrame)
    if not settingsFrame or not settingsFrame.menuButtonInfo then return end

    if not RHMSettingsUI._resetButton then
        RHMSettingsUI._resetButton = {
            inputAction = InputAction.MENU_EXTRA_1,
            text = g_i18n:hasText("rhm_reset") and g_i18n:getText("rhm_reset") or "Reset RH",
            callback = function()
                rhm_log("RHM [UI]: RHM: Reset button clicked!")
                if g_realisticHarvestManager and g_realisticHarvestManager.settings then
                    g_realisticHarvestManager.settings:resetToDefaults()
                    RHMSettingsUI.refreshUI(g_realisticHarvestManager.settings)
                end
            end,
            showWhenPaused = true
        }
    end

    for _, btn in ipairs(settingsFrame.menuButtonInfo) do
        if btn == RHMSettingsUI._resetButton then return end
    end

    table.insert(settingsFrame.menuButtonInfo, RHMSettingsUI._resetButton)
    settingsFrame:setMenuButtonInfoDirty()
    rhm_log("RHM [UI]: RHM: Reset button added to footer! (X key)")
end
