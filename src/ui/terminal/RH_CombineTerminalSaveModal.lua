-- EN: OEM-styled Save Profile Modal dialog for RH_CombineTerminalController (802x640 artboard).
--     Uses RH_UITheme + RH_UIWidgets exclusively (no legacy Classic Tablet slices or figmaToScreen).
-- UA: Модальне вікно збереження профілю в стилі OEM для RH_CombineTerminalController (802x640).
--     Використовує виключно RH_UITheme + RH_UIWidgets (без застарілих Classic Tablet спрайтів).

local C_FILL = RH_UITheme.FILL
local C_TXT = RH_UITheme.TXT
local oemRect = RH_UIWidgets.oemRect
local drawCard = RH_UIWidgets.drawCard
local drawTextAt = RH_UIWidgets.drawTextAt
local drawDivider = RH_UIWidgets.drawDivider
local tr = RH_UIWidgets.tr

local ART_W = 802
local ART_H = 640

function RH_CombineTerminalController:openSaveProfileDialog(memory)
    if not memory then return end
    local cropName = memory.currentCrop or "WHEAT"
    local cropTitle = cropName
    if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropDisplayName then
        cropTitle = RHM_CombineSettingsDatabase:getCropDisplayName(cropName)
    end

    local v = self.activeVehicle
    local spec = v and v.spec_rhm_Combine
    local isMoistureEnabled = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.enableMoisture == false)
    local moist = isMoistureEnabled and ((spec and spec.data and spec.data.moisture) or 0) or 0
    if isMoistureEnabled and moist <= 0 and RHM_MoistureAdapter and RHM_MoistureAdapter.getStandingCropMoisture then
        local fillType = (spec and spec.lastFillType) or cropName
        moist = RHM_MoistureAdapter.getStandingCropMoisture(v, fillType) or 0
    end
    local mLimit = (spec and spec.data and spec.data.moistureLimit) or 14.0
    local mMode = (spec and spec.data and spec.data.moistureMode) or "grain"
    if (not mLimit or mLimit <= 0) and RHM_MoistureAdapter and RHM_MoistureAdapter.getCropMoistureLimit then
        mLimit = RHM_MoistureAdapter.getCropMoistureLimit(cropName, spec and spec.lastFillType,
            spec and spec.machineType, spec and spec.data and spec.data.isPickup) or 14.0
    end

    local condTag = ""
    if moist > (mLimit + 1.5) then
        condTag = (mMode == "soil") and string.format("Mud %.0f%%", moist) or string.format("Wet %.0f%%", moist)
    elseif moist > 0 then
        condTag = string.format("Dry %.0f%%", moist)
    end

    local defaultName = tostring(cropTitle or cropName)
    if condTag ~= "" then
        defaultName = string.format("%s - %s", defaultName, condTag)
    end

    self.saveModalCropName = cropName
    self.saveModalCropTitle = tostring(cropTitle or cropName)
    self.saveModalText = defaultName
    self.isSaveModalOpen = true
    self.saveModalCursorTimer = 0

    if g_inputBinding and g_inputBinding.setContext then
        g_inputBinding:setContext("RHM_PROFILE_INPUT", true, false)
        self._hasProfileInputContext = true
    end
end

function RH_CombineTerminalController:closeSaveProfileModal()
    if not self.isSaveModalOpen then return end
    self.isSaveModalOpen = false
    if self._hasProfileInputContext and g_inputBinding and g_inputBinding.revertContext then
        g_inputBinding:revertContext(false)
    end
    self._hasProfileInputContext = false
end

function RH_CombineTerminalController:confirmSaveProfileModal(memory)
    memory = memory or (self.activeVehicle and self.activeVehicle.spec_rhm_Combine and self.activeVehicle.spec_rhm_Combine.combineMemory)
    if not memory then
        self:closeSaveProfileModal()
        return
    end
    local cropName = self.saveModalCropName or memory.currentCrop or "WHEAT"
    local rawText = tostring(self.saveModalText or ""):match("^%s*(.-)%s*$")
    if not rawText or rawText == "" then
        rawText = tostring(self.saveModalCropTitle or cropName)
    end

    if memory.saveCurrentProfileNamed then
        memory:saveCurrentProfileNamed(rawText, cropName)
    elseif memory.saveCurrentProfile then
        memory:saveCurrentProfile(cropName)
    end

    self:closeSaveProfileModal()
    local msg = string.format(tr("rhm_msg_profile_saved", "Profile saved: %s"), rawText)
    if RHM_NotificationManager and RHM_NotificationManager.INSTANCE then
        RHM_NotificationManager.INSTANCE:showNotification("Realistic Harvesting", msg, 4000)
    end
end

function RH_CombineTerminalController:appendSaveModalTag(tagStr)
    if not tagStr or tagStr == "" then return end
    local cur = tostring(self.saveModalText or ""):match("^%s*(.-)%s*$") or ""
    if cur == "" then
        self.saveModalText = tagStr
    elseif not string.find(string.upper(cur), string.upper(tagStr), 1, true) then
        local candidate = cur .. " - " .. tagStr
        local maxLen = 38
        local len = (utf8Strlen and utf8Strlen(candidate)) or RH_UIWidgets.utf8CharBounds(candidate, nil)
        if len <= maxLen then
            self.saveModalText = candidate
        end
    end
end

function RH_CombineTerminalController:keyEvent(unicode, sym, modifier, isDown)
    if not self.isOpen or not self.isSaveModalOpen then
        return false
    end
    if not isDown then
        return true
    end

    if sym == Input.KEY_esc then
        self:closeSaveProfileModal()
        return true
    elseif sym == Input.KEY_return or sym == Input.KEY_KP_enter then
        self:confirmSaveProfileModal()
        return true
    elseif sym == Input.KEY_backspace then
        local cur = tostring(self.saveModalText or "")
        local len = (utf8Strlen and utf8Strlen(cur)) or string.len(cur)
        if len > 0 then
            if utf8Substr then
                self.saveModalText = utf8Substr(cur, 0, len - 1)
            else
                local byteEnd = RH_UIWidgets.utf8CharBounds(cur, len - 1)
                self.saveModalText = string.sub(cur, 1, byteEnd)
            end
        end
        return true
    elseif unicode and unicode >= 32 and unicode ~= 127 then
        local cur = tostring(self.saveModalText or "")
        local len = (utf8Strlen and utf8Strlen(cur)) or RH_UIWidgets.utf8CharBounds(cur, nil)
        if len < 38 then
            local ch = (unicodeToUtf8 and unicodeToUtf8(unicode)) or (unicode < 128 and string.char(unicode)) or ""
            if ch ~= "" then
                self.saveModalText = cur .. ch
            end
        end
        return true
    end

    return true
end

function RH_CombineTerminalController:drawSaveProfileModal(spec, memory, fScale)
    local ui = self.ui
    fScale = fScale or (ui.h / ART_H)
    local drawOemButton = RH_CombineTerminalView.drawOemButton

    -- Discard underlying terminal buttons/sliders while modal is active so clicks only hit modal controls
    local btns = self.buttons
    for i = #btns, 1, -1 do btns[i] = nil end
    local slds = self.sliders
    for i = #slds, 1, -1 do slds[i] = nil end

    -- Subtle scrim covering the inner terminal body (between header and dock)
    local sx, sy, sw, sh = oemRect(self, 10, 62, ART_W - 20, 496, ART_W, ART_H)
    self:drawRect(sx, sy, sw, sh, RH_UITheme.MODAL_SCRIM)

    -- Centered matte charcoal OEM card (540 x 264 inside 802x640 artboard)
    local mFX, mFY, mFW, mFH = 131, 188, 540, 264
    local mX, mY, mW, mH = oemRect(self, mFX, mFY, mFW, mFH, ART_W, ART_H)
    drawCard(self, mX, mY, mW, mH, C_FILL.chassis, C_FILL.chassisBrd, 8, 1)

    -- Header: lime accent notch + bold title + crop badge
    local nX, nY, nW, nH = oemRect(self, mFX + 24, mFY + 22, 8, 16, ART_W, ART_H)
    if self.uiUVs and self.uiUVs["category_notch"] then
        self:drawUITexture("category_notch", nX, nY, nW, nH, C_FILL.white)
    else
        drawCard(self, nX, nY, nW, nH, C_FILL.lime, nil, 3)
    end

    local titleStr = string.upper(tr("rhm_ui_btn_save_profile", "SAVE PROFILE"))
    local hX, hY, _, hH = oemRect(self, mFX + 38, mFY + 22, 300, 16, ART_W, ART_H)
    local hFont = 12.0 * fScale
    drawTextAt(hX, hY + (hH - hFont * 0.72) * 0.5, hFont, titleStr, C_TXT.white, RenderText.ALIGN_LEFT, true)

    local cropBadge = string.upper(tostring(self.saveModalCropTitle or (memory and memory.currentCrop) or "CROP"))
    local bX, bY, bW, bH = oemRect(self, mFX + mFW - 24 - 116, mFY + 19, 116, 22, ART_W, ART_H)
    drawCard(self, bX, bY, bW, bH, C_FILL.limeDarkBg, C_FILL.limeDarkBrd, 4, 1)
    local bFont = 9.4 * fScale
    drawTextAt(bX + bW * 0.5, bY + (bH - bFont * 0.72) * 0.5, bFont,
        RH_UIWidgets.utf8FitText(cropBadge, bW - 8 / (g_screenWidth or 1920), bFont, true),
        C_TXT.limeBright, RenderText.ALIGN_CENTER, true)

    drawDivider(self, mFX + 24, mFY + 50, mFW - 48, ART_W, ART_H)

    -- Text input field (recessed matte groove + lime caret bar)
    local inX, inY, inW, inH = oemRect(self, mFX + 24, mFY + 66, mFW - 48, 44, ART_W, ART_H)
    drawCard(self, inX, inY, inW, inH, C_FILL.trackBg, C_FILL.cardBrd, 5, 1)

    local barX, barY, barW, barH = oemRect(self, mFX + 34, mFY + 77, 4, 22, ART_W, ART_H)
    drawCard(self, barX, barY, barW, barH, C_FILL.lime, nil, 2)

    self.saveModalCursorTimer = ((self.saveModalCursorTimer or 0) + 16) % 1000
    local cursorChar = (self.saveModalCursorTimer < 520) and "|" or ""
    local shownText = tostring(self.saveModalText or "") .. cursorChar

    local txtX, _, txtMaxW, _ = oemRect(self, mFX + 48, mFY + 66, mFW - 166, 44, ART_W, ART_H)
    local inFont = 13.0 * fScale
    drawTextAt(txtX, inY + (inH - inFont * 0.72) * 0.5, inFont,
        RH_UIWidgets.utf8FitText(shownText, txtMaxW, inFont, true),
        C_TXT.white, RenderText.ALIGN_LEFT, true)

    drawOemButton(self, mFX + mFW - 24 - 84, mFY + 76, 74, 24, "CLEAR", function()
        self.saveModalText = tostring(self.saveModalCropTitle or "")
    end, C_FILL.redBg, C_FILL.redBrd, C_TXT.red, 9.0, fScale, C_FILL.redHover, C_FILL.redBrd, C_TXT.white, 4)

    -- 5 quick context tag chips
    local v = self.activeVehicle
    local moist = (spec and spec.data and spec.data.moisture) or 0
    local wetTag = (moist > 0) and string.format("Wet %.0f%%", moist) or "Wet"
    local dryTag = (moist > 0) and string.format("Dry %.0f%%", moist) or "Dry"
    local vehName = (v and v.getName and v:getName()) or "Combine"
    vehName = RH_UIWidgets.utf8Truncate(vehName, 11)
    local fieldId = (spec and spec.trip and spec.trip.fieldId and spec.trip.fieldId > 0 and spec.trip.fieldId)
        or (spec and spec._lastDetectedFieldId and spec._lastDetectedFieldId > 0 and spec._lastDetectedFieldId)
        or 0
    local fieldTag = (fieldId > 0) and string.format("Field %d", fieldId) or "Field 1"
    local loadVal = (memory and memory.currentSettings and memory.currentSettings.targetEngineLoad) or 90
    local loadTag = string.format("Load %d%%", loadVal)

    local chipY = mFY + 124
    local chipW = 90
    local chipH = 24
    local chipGap = 10
    drawOemButton(self, mFX + 25 + 0 * (chipW + chipGap), chipY, chipW, chipH, "+ " .. dryTag,
        function() self:appendSaveModalTag(dryTag) end,
        C_FILL.cardBg, C_FILL.btnBrd, C_TXT.dim, 9.0, fScale, C_FILL.limeDarkBg, C_FILL.limeDarkBrd, C_TXT.limeBright, 4)
    drawOemButton(self, mFX + 25 + 1 * (chipW + chipGap), chipY, chipW, chipH, "+ " .. wetTag,
        function() self:appendSaveModalTag(wetTag) end,
        C_FILL.cardBg, C_FILL.btnBrd, C_TXT.dim, 9.0, fScale, C_FILL.limeDarkBg, C_FILL.limeDarkBrd, C_TXT.limeBright, 4)
    drawOemButton(self, mFX + 25 + 2 * (chipW + chipGap), chipY, chipW, chipH, "+ " .. vehName,
        function() self:appendSaveModalTag(vehName) end,
        C_FILL.cardBg, C_FILL.btnBrd, C_TXT.dim, 9.0, fScale, C_FILL.limeDarkBg, C_FILL.limeDarkBrd, C_TXT.limeBright, 4)
    drawOemButton(self, mFX + 25 + 3 * (chipW + chipGap), chipY, chipW, chipH, "+ " .. fieldTag,
        function() self:appendSaveModalTag(fieldTag) end,
        C_FILL.cardBg, C_FILL.btnBrd, C_TXT.dim, 9.0, fScale, C_FILL.limeDarkBg, C_FILL.limeDarkBrd, C_TXT.limeBright, 4)
    drawOemButton(self, mFX + 25 + 4 * (chipW + chipGap), chipY, chipW, chipH, "+ " .. loadTag,
        function() self:appendSaveModalTag(loadTag) end,
        C_FILL.cardBg, C_FILL.btnBrd, C_TXT.dim, 9.0, fScale, C_FILL.limeDarkBg, C_FILL.limeDarkBrd, C_TXT.limeBright, 4)

    -- Hint text & divider
    local _, hintY, _, _ = oemRect(self, mFX + 24, mFY + 164, mFW - 48, 16, ART_W, ART_H)
    drawTextAt(mX + mW * 0.5, hintY, 9.5 * fScale,
        "Type custom name on keyboard or click quick tags above  |  Enter = Save  |  Esc = Cancel",
        C_TXT.dim, RenderText.ALIGN_CENTER, false)

    drawDivider(self, mFX + 24, mFY + 190, mFW - 48, ART_W, ART_H)

    -- Footer buttons: [CANCEL] / [SAVE PROFILE]
    local btnCancelTxt = string.upper(tr("button_cancel", "CANCEL"))
    local btnSaveTxt = string.upper(tr("rhm_ui_btn_save_profile", "SAVE PROFILE"))

    drawOemButton(self, mFX + 74, mFY + 206, 184, 36, btnCancelTxt, function()
        self:closeSaveProfileModal()
    end, C_FILL.btnBg, C_FILL.btnBrd, C_TXT.text, 11.5, fScale, C_FILL.btnHover, C_FILL.btnHoverBrd, C_TXT.white, 5)

    drawOemButton(self, mFX + 278, mFY + 206, 188, 36, btnSaveTxt, function()
        self:confirmSaveProfileModal(memory)
    end, C_FILL.lime, C_FILL.lime, C_TXT.darkTxt, 11.5, fScale, C_FILL.limeHover, C_FILL.limeHover, C_TXT.darkTxt, 5)
end
