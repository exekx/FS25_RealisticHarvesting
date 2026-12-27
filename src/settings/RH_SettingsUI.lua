-- EN: Shared callback table. ONE function handles ALL options, keyed by menuOption.id.
-- UA: Спільна таблиця callbacks. ОДНА функція обробляє ВСІ опції, ключ — menuOption.id.
RH_SettingsUI = {}
RH_SettingsUI.controls = {}
RH_SettingsUI.callbacks = {}
RH_SettingsUI._onChangeFns = {}   -- per-option lambdas, dispatched from shared callback
RH_SettingsUI.injected = false
RH_SettingsUI._injectedSettingsPage = nil

local function getLiveSettings()
    return (g_realisticHarvestManager and g_realisticHarvestManager.settings) or RH_SettingsUI._settings
end

function RH_SettingsUI.onMissionUnload()
    RH_SettingsUI._settings = nil
    local inGameMenu = (g_gui and g_gui.screenControllers and InGameMenu and g_gui.screenControllers[InGameMenu]) or g_inGameMenu
    if inGameMenu == nil or inGameMenu.pageSettings ~= RH_SettingsUI._injectedSettingsPage then
        RH_SettingsUI.injected = false
        RH_SettingsUI._injectedSettingsPage = nil
        RH_SettingsUI.controls = {}
        RH_SettingsUI._onChangeFns = {}
    end
end

-- EN: Shared option changed callback.
--     FS25 calls: target.rhOnOptionChanged(target, state, menuOption)
-- UA: Спільний callback зміни опції.
function RH_SettingsUI.callbacks.rhOnOptionChanged(self, state, menuOption)
    rh_log("RH [UI]: RH: rhOnOptionChanged id=" .. tostring(menuOption and menuOption.id) .. " state=" .. tostring(state))
    if menuOption and menuOption.id then
        local fn = RH_SettingsUI._onChangeFns[menuOption.id]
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
        Logging.warning("RH: multiVolumeVoiceBox not found, skipping: " .. id)
        return nil
    end

    targetLayout = targetLayout or settingsPage.gameSettingsLayout
    if not targetLayout then
        Logging.error("RH: targetLayout not found for setting: " .. tostring(id))
        return nil
    end

    local box = originalBox:clone(targetLayout)
    box.id = "rh_" .. id .. "_box"

    local opt = box.elements and box.elements[1]
    if not opt then
        Logging.error("RH: box has no opt element for: " .. id)
        return nil
    end

    -- EN: Use the SAME callback name for ALL options, with opt.id used to dispatch.
    -- UA: Використовуємо ОДНЕ ім'я callback для ВСІХ опцій, opt.id використовується для диспетчеризації.
    opt.id = "rh_" .. id
    opt.target = RH_SettingsUI.callbacks
    opt:setCallback("onClickCallback", "rhOnOptionChanged")
    opt:setDisabled(false)

    -- EN: Store the per-option lambda so the shared callback can dispatch to it.
    RH_SettingsUI._onChangeFns["rh_" .. id] = function(s) if onChangeFn then onChangeFn(s) end end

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

    RH_SettingsUI.controls[id] = opt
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
function RH_SettingsUI.inject(settings)
    RH_SettingsUI._settings = settings

    local inGameMenu = (g_gui and g_gui.screenControllers and g_gui.screenControllers[InGameMenu]) or g_inGameMenu
    if not inGameMenu then
        return
    end

    local settingsPage = inGameMenu.pageSettings
    if not settingsPage then
        return
    end

    if RH_SettingsUI.injected and RH_SettingsUI._injectedSettingsPage == settingsPage then
        return
    end
    RH_SettingsUI.injected = false
    RH_SettingsUI._injectedSettingsPage = nil

    local gameLayout = settingsPage.gameSettingsLayout
    if not gameLayout then
        return
    end

    -- EN: CRITICAL – target object's name must match settingsPage.name so FocusManager registers our controls.
    -- UA: КРИТИЧНО – ім'я цільового об'єкту повинно відповідати settingsPage.name щоб FocusManager реєструвала наші елементи.
    RH_SettingsUI.callbacks.name = settingsPage.name

    local isAdmin = settings:canChangeServerSettings()

    -- EN: Target layouts (where options are injected in FS25 settings UI).
    -- UA: куди саме вставляти наші рядки в UI налаштувань.
    local generalLayout = settingsPage.generalSettingsLayout or settingsPage.generalLayout or gameLayout
    if not generalLayout then
        Logging.warning("RH: generalSettingsLayout not found; using gameSettingsLayout as fallback.")
        generalLayout = gameLayout
    end

    -- === GAME SETTINGS SECTION 1: Physics & Speed ===
    addSection(settingsPage, "rh_section_physics_speed", gameLayout)

    local diffOptions = {
        g_i18n:hasText("rh_diff_1") and g_i18n:getText("rh_diff_1") or "1",
        g_i18n:hasText("rh_diff_2") and g_i18n:getText("rh_diff_2") or "2",
        g_i18n:hasText("rh_diff_3") and g_i18n:getText("rh_diff_3") or "3",
    }

    local motorOpt = addMultiRow(settingsPage, gameLayout, "diff_motor", "rh_difficulty_motor", "rh_difficulty_motor_long",
        diffOptions, settings.difficultyMotor,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.difficultyMotor = val
            s:saveAndSync("difficultyMotor")
        end)
    RH_SettingsUI.difficultyMotorOption = motorOpt

    local speedOpt = addBinaryRow(settingsPage, gameLayout, "speedlimit", "rh_speedlimit_short", "rh_speedlimit_long",
        settings.enableSpeedLimit,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableSpeedLimit = val
            s:saveAndSync("enableSpeedLimit")
            RH_SettingsUI.refreshUI(s)
        end)
    RH_SettingsUI.speedLimitOption = speedOpt

    local govModeOptions = {
        g_i18n:hasText("rh_speed_governor_predictive") and g_i18n:getText("rh_speed_governor_predictive") or "Predictive PI",
        g_i18n:hasText("rh_speed_governor_tier_based") and g_i18n:getText("rh_speed_governor_tier_based") or "Tier-Based",
    }
    local initGovMode = math.min(2, math.max(1, settings.speedGovernorMode or 1))
    local govModeOpt = addMultiRow(settingsPage, gameLayout, "speed_governor_mode", "rh_speed_governor_mode_short", "rh_speed_governor_mode_long",
        govModeOptions, initGovMode,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.speedGovernorMode = val
            s:saveAndSync("speedGovernorMode")
        end)
    RH_SettingsUI.speedGovernorModeOption = govModeOpt

    local unloadingLoadOpt = addBinaryRow(settingsPage, gameLayout, "unloading_load", "rh_unloading_load_short", "rh_unloading_load_long",
        settings.enableUnloadingLoad ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableUnloadingLoad = val
            s:saveAndSync("enableUnloadingLoad")
        end)
    RH_SettingsUI.unloadingLoadOption = unloadingLoadOpt

    local cropLossOpt = addBinaryRow(settingsPage, gameLayout, "croploss", "rh_croploss_short", "rh_croploss_long",
        settings.enableCropLoss,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableCropLoss = val
            s:saveAndSync("enableCropLoss")
            RH_SettingsUI.refreshUI(s)
        end)
    RH_SettingsUI.cropLossOption = cropLossOpt

    local lossOpt = addMultiRow(settingsPage, gameLayout, "diff_loss", "rh_difficulty_loss", "rh_difficulty_loss_long",
        diffOptions, settings.difficultyLoss,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.difficultyLoss = val
            s:saveAndSync("difficultyLoss")
        end)
    RH_SettingsUI.difficultyLossOption = lossOpt

    local qualityModeOptions = {
        g_i18n:hasText("rh_grain_quality_off") and g_i18n:getText("rh_grain_quality_off") or "Off",
        g_i18n:hasText("rh_grain_quality_analytics") and g_i18n:getText("rh_grain_quality_analytics") or "Analytics Only",
        g_i18n:hasText("rh_grain_quality_full") and g_i18n:getText("rh_grain_quality_full") or "Full (Pricing)",
    }
    local qualityModeOpt = addMultiRow(settingsPage, gameLayout, "grain_quality_mode", "rh_grain_quality_mode_short", "rh_grain_quality_mode_long",
        qualityModeOptions, settings.grainQualityMode or 3,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.grainQualityMode = val
            s:saveAndSync("grainQualityMode")
        end)
    RH_SettingsUI.grainQualityModeOption = qualityModeOpt

    -- === GAME SETTINGS SECTION 2: Environment & Field Factors ===
    addSection(settingsPage, "rh_section_environment", gameLayout)

    local moistureEnableOpt = addBinaryRow(settingsPage, gameLayout, "moisture_enable", "rh_moisture_enable_short", "rh_moisture_enable_long",
        settings.enableMoisture,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableMoisture = val
            s:saveAndSync("enableMoisture")
            RH_SettingsUI.refreshUI(s)
        end)
    RH_SettingsUI.moistureEnableOption = moistureEnableOpt

    local moistureSourceOptions = {
        g_i18n:hasText("rh_moisture_source_native") and g_i18n:getText("rh_moisture_source_native") or "Built-in (RH)",
        g_i18n:hasText("rh_moisture_source_external") and g_i18n:getText("rh_moisture_source_external") or "External Sync",
    }
    local moistureSourceOpt = addMultiRow(settingsPage, gameLayout, "moisture_source", "rh_moisture_source_title", "rh_moisture_source_desc",
        moistureSourceOptions, (settings.moistureSource == 2) and 2 or 1,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.moistureSource = val
            s:saveAndSync("moistureSource")
        end)
    RH_SettingsUI.moistureSourceOption = moistureSourceOpt

    local weedLoadOpt = addBinaryRow(settingsPage, gameLayout, "weed_load", "rh_weedload_short", "rh_weedload_long",
        settings.enableWeedLoad ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableWeedLoad = val
            s:saveAndSync("enableWeedLoad")
            RH_SettingsUI.refreshUI(s)
        end)
    RH_SettingsUI.weedLoadOption = weedLoadOpt

    local weedSlowdownOpt = addBinaryRow(settingsPage, gameLayout, "weed_slowdown", "rh_setting_weed_slowdown_title", "rh_setting_weed_slowdown_desc",
        settings.enableWeedSlowdown ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableWeedSlowdown = val
            s:saveAndSync("enableWeedSlowdown")
        end)
    RH_SettingsUI.weedSlowdownOption = weedSlowdownOpt

    local slopeLossOpt = addBinaryRow(settingsPage, gameLayout, "slope_loss", "rh_slopeloss_short", "rh_slopeloss_long",
        settings.enableSlopeLoss ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableSlopeLoss = val
            s:saveAndSync("enableSlopeLoss")
        end)
    RH_SettingsUI.slopeLossOption = slopeLossOpt

    local wearLossOpt = addBinaryRow(settingsPage, gameLayout, "wear_loss", "rh_setting_wear_loss_short", "rh_setting_wear_loss_long",
        settings.enableWearLoss ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableWearLoss = val
            s:saveAndSync("enableWearLoss")
        end)
    RH_SettingsUI.wearLossOption = wearLossOpt

    -- === GAME SETTINGS SECTION 3: Clogging ===
    addSection(settingsPage, "rh_section_clogging", gameLayout)

    local clogModeOptions = {
        g_i18n:hasText("rh_clog_mode_off") and g_i18n:getText("rh_clog_mode_off") or "Off",
        g_i18n:hasText("rh_clog_mode_reverse") and g_i18n:getText("rh_clog_mode_reverse") or "Reverse Only",
        g_i18n:hasText("rh_clog_mode_realistic") and g_i18n:getText("rh_clog_mode_realistic") or "Realistic (Reverse + On-Foot)",
    }
    local clogModeOpt = addMultiRow(settingsPage, gameLayout, "clog_mode", "rh_setting_clog_mode_title", "rh_setting_clog_mode_desc",
        clogModeOptions, settings.cloggingMode or 2,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.cloggingMode = val
            s:saveAndSync("cloggingMode")
            RH_SettingsUI.refreshUI(s)
        end)
    RH_SettingsUI.cloggingModeOption = clogModeOpt

    local clogSensOptions = {
        g_i18n:hasText("rh_clog_sens_low") and g_i18n:getText("rh_clog_sens_low") or "Low (0.6x)",
        g_i18n:hasText("rh_clog_sens_std") and g_i18n:getText("rh_clog_sens_std") or "Standard (1.0x)",
        g_i18n:hasText("rh_clog_sens_high") and g_i18n:getText("rh_clog_sens_high") or "High (1.5x)",
    }
    local clogSensOpt = addMultiRow(settingsPage, gameLayout, "clog_sens", "rh_setting_clog_sens_title", "rh_setting_clog_sens_desc",
        clogSensOptions, settings.clogSensitivity or 2,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.clogSensitivity = val
            s:saveAndSync("clogSensitivity")
        end)
    RH_SettingsUI.clogSensitivityOption = clogSensOpt

    local clogFactorsOptions = {
        g_i18n:hasText("rh_clog_factors_overload") and g_i18n:getText("rh_clog_factors_overload") or "Overload Only",
        g_i18n:hasText("rh_clog_factors_all") and g_i18n:getText("rh_clog_factors_all") or "All (Load + Moisture & Weeds)",
    }
    local clogFactorsOpt = addMultiRow(settingsPage, gameLayout, "clog_factors", "rh_setting_clog_factors_title", "rh_setting_clog_factors_desc",
        clogFactorsOptions, settings.clogFactors or 2,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.clogFactors = val
            s:saveAndSync("clogFactors")
        end)
    RH_SettingsUI.clogFactorsOption = clogFactorsOpt

    local clogSlowdownOpt = addBinaryRow(settingsPage, gameLayout, "clog_slowdown", "rh_setting_clog_slowdown_title", "rh_setting_clog_slowdown_desc",
        settings.clogAutoSlowdown ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.clogAutoSlowdown = val
            s:saveAndSync("clogAutoSlowdown")
        end)
    RH_SettingsUI.clogAutoSlowdownOption = clogSlowdownOpt

    -- === GAME SETTINGS SECTION 4: Controls, AI & Trip ===
    addSection(settingsPage, "rh_section_controls_ai", gameLayout)

    local tierProgOptions = {
        g_i18n:hasText("rh_setting_tier_prog_realistic") and g_i18n:getText("rh_setting_tier_prog_realistic") or "Realistic Progression",
        g_i18n:hasText("rh_setting_tier_prog_free") and g_i18n:getText("rh_setting_tier_prog_free") or "Free Telemetry",
    }
    local tierProgOpt = addMultiRow(settingsPage, gameLayout, "tier_progression_mode", "rh_setting_tier_prog_title", "rh_setting_tier_prog_desc",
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
    RH_SettingsUI.tierProgressionModeOption = tierProgOpt

    local aiTuningOptions = {
        g_i18n:hasText("rh_setting_ai_tuning_keep") and g_i18n:getText("rh_setting_ai_tuning_keep") or "Keep Player Settings",
        g_i18n:hasText("rh_setting_ai_tuning_auto") and g_i18n:getText("rh_setting_ai_tuning_auto") or "Always Auto-Tune",
        g_i18n:hasText("rh_setting_ai_tuning_disabled") and g_i18n:getText("rh_setting_ai_tuning_disabled") or "Disabled",
    }
    local aiTuningOpt = addMultiRow(settingsPage, gameLayout, "ai_tuning", "rh_setting_ai_tuning", "rh_setting_ai_tuning_long",
        aiTuningOptions, settings.aiHelperTuning or 1,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.aiHelperTuning = val
            s:saveAndSync("aiHelperTuning")
        end)
    RH_SettingsUI.aiTuningOption = aiTuningOpt

    local indepLaunchOpt = addBinaryRow(settingsPage, gameLayout, "indep_launch", "rh_indep_launch_short", "rh_indep_launch_long",
        settings.enableIndependentLaunch ~= false,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.enableIndependentLaunch = val
            s:saveAndSync("enableIndependentLaunch")
        end)
    RH_SettingsUI.independentLaunchOption = indepLaunchOpt

    local autoResetOptions = {
        g_i18n:hasText("rh_setting_autoreset_smart") and g_i18n:getText("rh_setting_autoreset_smart") or "Smart (Field/Crop)",
        g_i18n:hasText("rh_setting_autoreset_crop") and g_i18n:getText("rh_setting_autoreset_crop") or "Crop Change Only",
        g_i18n:hasText("rh_setting_autoreset_disabled") and g_i18n:getText("rh_setting_autoreset_disabled") or "Disabled (Manual)",
    }
    local autoResetOpt = addMultiRow(settingsPage, gameLayout, "autoreset_mode", "rh_setting_autoreset_title", "rh_setting_autoreset_desc",
        autoResetOptions, settings.autoResetTripMode or 1,
        function(val)
            local s = getLiveSettings()
            if not s or not s:canChangeServerSettings() then return end
            s.autoResetTripMode = val
            s:saveAndSync("autoResetTripMode")
        end)
    RH_SettingsUI.autoResetOption = autoResetOpt

    -- === GENERAL SETTINGS SECTION 1: HUD & Visuals ===
    addSection(settingsPage, "rh_section_visuals", generalLayout)

    RH_SettingsUI.hudOption = addBinaryRow(settingsPage, generalLayout, "show_hud", "rh_hud_short", "rh_hud_long",
        settings.showHUD, function(val)
            local s = getLiveSettings()
            if not s then return end
            s.showHUD = val
            s:save()
            RH_SettingsUI.refreshUI(s)
        end)

    local hudStyleOptions = {
        g_i18n:hasText("rh_hud_style_compact") and g_i18n:getText("rh_hud_style_compact") or "Compact (4 Cells)",
        g_i18n:hasText("rh_hud_style_expanded") and g_i18n:getText("rh_hud_style_expanded") or "Yield Monitor (8 Cells)",
    }
    RH_SettingsUI.hudStyleOption = addMultiRow(settingsPage, generalLayout, "hud_style", "rh_hud_style_title", "rh_hud_style_desc",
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
        g_i18n:hasText("rh_hud_layout_oem") and g_i18n:getText("rh_hud_layout_oem") or "OEM Modern (Inline)",
        g_i18n:hasText("rh_hud_layout_card") and g_i18n:getText("rh_hud_layout_card") or "Precision Card (Header Top)",
    }
    RH_SettingsUI.hudLayoutOption = addMultiRow(settingsPage, generalLayout, "hud_layout", "rh_hud_layout_title", "rh_hud_layout_desc",
        hudLayoutOptions, (settings.hudLayout == 2) and 2 or 1,
        function(val)
            local s = getLiveSettings()
            if not s then return end
            s:setHudLayout(val)
        end)

    RH_SettingsUI.terminalStyleOption = nil

    RH_SettingsUI.loadOption = addBinaryRow(settingsPage, generalLayout, "show_load", "rh_show_load_short", "rh_show_load_long",
        settings.showLoad, function(val) local s = getLiveSettings(); if s then s.showLoad = val; s:save() end end)

    RH_SettingsUI.speedDisplayOption = addBinaryRow(settingsPage, generalLayout, "show_speed", "rh_show_speed_short", "rh_show_speed_long",
        settings.showSpeed, function(val) local s = getLiveSettings(); if s then s.showSpeed = val; s:save() end end)

    RH_SettingsUI.cropLossVisOption = addBinaryRow(settingsPage, generalLayout, "show_croploss", "rh_show_croploss_short", "rh_show_croploss_long",
        settings.showCropLoss, function(val) local s = getLiveSettings(); if s then s.showCropLoss = val; s:save() end end)

    RH_SettingsUI.moistureVisOption = addBinaryRow(settingsPage, generalLayout, "show_moisture", "rh_show_moisture_short", "rh_show_moisture_long",
        settings.showMoisture, function(val) local s = getLiveSettings(); if s then s.showMoisture = val; s:save() end end)

    RH_SettingsUI.yieldOption = addBinaryRow(settingsPage, generalLayout, "show_yield", "rh_show_yield_short", "rh_show_yield_long",
        settings.showYield, function(val) local s = getLiveSettings(); if s then s.showYield = val; s:save() end end)

    RH_SettingsUI.prodOption = addBinaryRow(settingsPage, generalLayout, "show_prod", "rh_show_productivity_short", "rh_show_productivity_long",
        settings.showProductivity, function(val) local s = getLiveSettings(); if s then s.showProductivity = val; s:save() end end)

    -- === GENERAL SETTINGS SECTION 2: Units & Hints ===
    addSection(settingsPage, "rh_section_units_hints", generalLayout)

    local unitOptions = {
        g_i18n:hasText("rh_unit_metric")   and g_i18n:getText("rh_unit_metric")   or "Metric",
        g_i18n:hasText("rh_unit_imperial") and g_i18n:getText("rh_unit_imperial") or "Imperial",
        g_i18n:hasText("rh_unit_bushels")  and g_i18n:getText("rh_unit_bushels")  or "Bushels",
    }
    RH_SettingsUI.unitOption = addMultiRow(settingsPage, generalLayout, "units", "rh_units_short", "rh_units_long",
        unitOptions, settings.unitSystem,
        function(val) local s = getLiveSettings(); if s then s.unitSystem = val; s:save() end end)

    RH_SettingsUI.tutorialsOption = addBinaryRow(settingsPage, generalLayout, "enable_tutorials", "rh_setting_enableTutorials", "rh_setting_enableTutorials_long",
        settings.enableTutorials, function(val) local s = getLiveSettings(); if s then s.enableTutorials = val; s:save() end end)

    -- === GENERAL SETTINGS SECTION 3: Audio ===
    addSection(settingsPage, "rh_section_audio", generalLayout)

    local alarmModeOptions = {
        g_i18n:hasText("rh_alarm_mode_smart") and g_i18n:getText("rh_alarm_mode_smart") or "Smart (3 Beeps)",
        g_i18n:hasText("rh_alarm_mode_continuous") and g_i18n:getText("rh_alarm_mode_continuous") or "Continuous",
        g_i18n:hasText("rh_alarm_mode_off") and g_i18n:getText("rh_alarm_mode_off") or "Off"
    }
    local currentAlarmMode = settings.alarmMode or (settings.enableAlarmSound == false and 3 or 1)
    if currentAlarmMode < 1 or currentAlarmMode > 3 then currentAlarmMode = 1 end

    RH_SettingsUI.alarmSoundOption = addMultiRow(settingsPage, generalLayout, "alarm_sounds", "rh_alarm_sounds_short", "rh_alarm_sounds_long",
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

    RH_SettingsUI.soundVolumeOption = addMultiRow(settingsPage, generalLayout, "sound_volume", "rh_sound_volume_short", "rh_sound_volume_long",
        volumeOptions, currentVolIndex,
        function(idx)
            local s = getLiveSettings()
            if not s then return end
            s.soundVolume = volumeValues[idx] or 1.0
            s:save()

            -- EN: Play audio preview beep so player immediately hears the volume level
            -- UA: Програємо тестовий біп, щоб гравець одразу почув рівень гучності
            if s.soundVolume > 0.01 and RH_Combine and RH_Combine.playAlarmSample then
                local vehicle = (g_localPlayer and g_localPlayer.getCurrentVehicle and g_localPlayer:getCurrentVehicle())
                    or (g_currentMission and g_currentMission.controlledVehicle)
                if not (vehicle and vehicle.spec_rh_Combine and vehicle.spec_rh_Combine.samples and vehicle.spec_rh_Combine.samples.overloadAlarm) then
                    local vehicles = (g_currentMission and g_currentMission.vehicleSystem and g_currentMission.vehicleSystem.vehicles)
                        or (g_currentMission and g_currentMission.vehicles)
                    if vehicles then
                        for _, v in ipairs(vehicles) do
                            if v.spec_rh_Combine and v.spec_rh_Combine.samples and v.spec_rh_Combine.samples.overloadAlarm then
                                vehicle = v
                                break
                            end
                        end
                    end
                end
                if vehicle and vehicle.spec_rh_Combine and vehicle.spec_rh_Combine.samples and vehicle.spec_rh_Combine.samples.overloadAlarm then
                    local sample = vehicle.spec_rh_Combine.samples.overloadAlarm
                    local prevGroup = sample.audioGroup
                    sample.audioGroup = AudioGroup.GUI or prevGroup
                    RH_Combine.playAlarmSample(vehicle, vehicle.spec_rh_Combine, s.soundVolume)
                    sample.audioGroup = prevGroup
                end
            end
        end)

    RH_SettingsUI.injected = true
    RH_SettingsUI._injectedSettingsPage = settingsPage
    RH_SettingsUI._settings = settings
    RH_SettingsUI.refreshUI(settings)

    if settingsPage.gameSettingsLayout then
        settingsPage.gameSettingsLayout:invalidateLayout()
    end
    if generalLayout and generalLayout ~= settingsPage.gameSettingsLayout and generalLayout.invalidateLayout then
        generalLayout:invalidateLayout()
    end

    rh_log("RH [UI]: RH: Settings injected successfully")
end

-- EN: Refreshes all controls to reflect the current settings state (called on menu open & parent toggle).
-- UA: Оновлює всі елементи відповідно до поточного стану налаштувань (викликається при відкритті меню та зміні залежних опцій).
function RH_SettingsUI.refreshUI(settings)
    if not RH_SettingsUI.injected then return end
    settings = settings or RH_SettingsUI._settings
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
    setOpt(RH_SettingsUI.difficultyMotorOption,   settings.difficultyMotor, not isAdmin)
    setOpt(RH_SettingsUI.speedLimitOption,        speedOn and 2 or 1, not isAdmin)
    setOpt(RH_SettingsUI.speedGovernorModeOption, math.min(2, math.max(1, settings.speedGovernorMode or 1)), (not isAdmin) or (not speedOn))
    setOpt(RH_SettingsUI.unloadingLoadOption,     (settings.enableUnloadingLoad ~= false) and 2 or 1, not isAdmin)
    setOpt(RH_SettingsUI.cropLossOption,          lossOn and 2 or 1, not isAdmin)
    setOpt(RH_SettingsUI.difficultyLossOption,    settings.difficultyLoss, (not isAdmin) or (not lossOn))
    setOpt(RH_SettingsUI.grainQualityModeOption,  settings.grainQualityMode or 3, not isAdmin)

    -- Game Settings: Environment & Field
    setOpt(RH_SettingsUI.moistureEnableOption,    moistOn and 2 or 1, not isAdmin)
    setOpt(RH_SettingsUI.moistureSourceOption,    (settings.moistureSource == 2) and 2 or 1, (not isAdmin) or (not moistOn))
    setOpt(RH_SettingsUI.weedLoadOption,          weedOn and 2 or 1, not isAdmin)
    setOpt(RH_SettingsUI.weedSlowdownOption,      (settings.enableWeedSlowdown ~= false) and 2 or 1, (not isAdmin) or (not weedOn))
    setOpt(RH_SettingsUI.slopeLossOption,         (settings.enableSlopeLoss ~= false) and 2 or 1, not isAdmin)
    setOpt(RH_SettingsUI.wearLossOption,          (settings.enableWearLoss ~= false) and 2 or 1, not isAdmin)

    -- Game Settings: Clogging
    setOpt(RH_SettingsUI.cloggingModeOption,      settings.cloggingMode or 2, not isAdmin)
    setOpt(RH_SettingsUI.clogSensitivityOption,   settings.clogSensitivity or 2, (not isAdmin) or (not clogOn))
    setOpt(RH_SettingsUI.clogFactorsOption,       settings.clogFactors or 2, (not isAdmin) or (not clogOn))
    setOpt(RH_SettingsUI.clogAutoSlowdownOption,  (settings.clogAutoSlowdown ~= false) and 2 or 1, (not isAdmin) or (not clogOn))

    -- Game Settings: Controls, AI & Trip
    setOpt(RH_SettingsUI.tierProgressionModeOption, (settings.tierProgressionMode == 2) and 2 or 1, not isAdmin)
    setOpt(RH_SettingsUI.aiTuningOption,          settings.aiHelperTuning or 1, not isAdmin)
    setOpt(RH_SettingsUI.independentLaunchOption, (settings.enableIndependentLaunch ~= false) and 2 or 1, not isAdmin)
    setOpt(RH_SettingsUI.autoResetOption,         settings.autoResetTripMode or 1, not isAdmin)

    -- General Settings: HUD & Visuals
    setOpt(RH_SettingsUI.hudOption,               hudOn and 2 or 1, false)
    setOpt(RH_SettingsUI.hudStyleOption,          settings.hudStyle or 2, not hudOn)
    setOpt(RH_SettingsUI.hudLayoutOption,         (settings.hudLayout == 2) and 2 or 1, not hudOn)
    setOpt(RH_SettingsUI.loadOption,              settings.showLoad and 2 or 1, not hudOn)
    setOpt(RH_SettingsUI.speedDisplayOption,      settings.showSpeed and 2 or 1, not hudOn)
    setOpt(RH_SettingsUI.cropLossVisOption,       settings.showCropLoss and 2 or 1, not hudOn)
    setOpt(RH_SettingsUI.moistureVisOption,       settings.showMoisture and 2 or 1, not hudOn)
    setOpt(RH_SettingsUI.yieldOption,             settings.showYield and 2 or 1, not hudOn)
    setOpt(RH_SettingsUI.prodOption,              settings.showProductivity and 2 or 1, not hudOn)

    -- General Settings: Units & Hints
    setOpt(RH_SettingsUI.unitOption,              settings.unitSystem, false)
    setOpt(RH_SettingsUI.tutorialsOption,         (settings.enableTutorials ~= false) and 2 or 1, false)

    -- General Settings: Audio
    local currentAlarmMode = settings.alarmMode or (settings.enableAlarmSound == false and 3 or 1)
    if currentAlarmMode < 1 or currentAlarmMode > 3 then currentAlarmMode = 1 end
    setOpt(RH_SettingsUI.alarmSoundOption, currentAlarmMode, false)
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
    setOpt(RH_SettingsUI.soundVolumeOption, volIdx, false)
end

---EN: Installs global class-level hooks on InGameMenu and InGameMenuSettingsFrame to inject RH settings.
---    Avoids shadowing pageSettings.onFrameOpen on the instance so external settings UIs remain compatible.
---UA: Встановлює хуки рівня класу для InGameMenu та InGameMenuSettingsFrame для ін'єкції налаштувань RH.
---    Не перезаписує pageSettings.onFrameOpen на екземплярі, зберігаючи сумісність із зовнішніми меню налаштувань.
function RH_SettingsUI.installMenuHooks()
    if not g_gui then
        return
    end

    local function ensureAdditionalGameSettings()
        if g_additionalSettingsManager and g_additionalSettingsManager.settingsPage then
            if g_additionalSettingsManager.settingsPage.updateAlternating then
                g_additionalSettingsManager.settingsPage:updateAlternating()
            end
        end
    end

    if InGameMenu and InGameMenu.onMenuOpened and not RH_SettingsUI._inGameMenuOpenedHooked then
        InGameMenu.onMenuOpened = Utils.appendedFunction(
            InGameMenu.onMenuOpened,
            function()
                local mgr = g_realisticHarvestManager
                if mgr and mgr.settings then
                    RH_SettingsUI.inject(mgr.settings)
                    RH_SettingsUI.refreshUI(mgr.settings)
                    ensureAdditionalGameSettings()
                end
            end
        )
        RH_SettingsUI._inGameMenuOpenedHooked = true
    end

    if InGameMenuSettingsFrame and InGameMenuSettingsFrame.onFrameOpen and not RH_SettingsUI._settingsFrameClassHooked then
        InGameMenuSettingsFrame.onFrameOpen = Utils.prependedFunction(
            InGameMenuSettingsFrame.onFrameOpen,
            function()
                local mgr = g_realisticHarvestManager
                if mgr and mgr.settings then
                    RH_SettingsUI.inject(mgr.settings)
                    RH_SettingsUI.refreshUI(mgr.settings)
                    ensureAdditionalGameSettings()
                end
            end
        )
        RH_SettingsUI._settingsFrameClassHooked = true
    end
end
