-- EN: Polished 4-tab OEM Combine Operator Terminal (802x640) using tablet_mini_chassis 9-slice from rhm_atlas.dds (#191919):
--     Tab 1 HARVEST (ЖНИВА), Tab 2 SETTINGS (НАЛАШТ.), Tab 3 SYSTEMS (СИСТЕМИ), Tab 4 PROFILES (ПРОФІЛІ).
--     Matte opaque Linear RGB charcoal surfaces (zero border bleed, zero pitch-black holes),
--     honest clickability/disabled states, complete hover feedback, native sprite proportions,
--     and Classic-grade interactive draggable metallic sliders.
-- UA: Допрацьований 4-вкладочний OEM-термінал комбайна (802x640) на базі 9-slice tablet_mini_chassis з rhm_atlas.dds (#191919):
--     1 ЖНИВА, 2 НАЛАШТ., 3 СИСТЕМИ, 4 ПРОФІЛІ.
--     Матові непрозорі графітові поверхні Linear RGB (без просвічування рамок і чорних дір),
--     коректні клікабельні/неактивні стани, повна підсвітка при наведенні, правильні пропорції спрайтів
--     та повноцінні перетягувані металеві повзунки.

RHM_CombineOEMTerminal = {}
RHM_CombineOEMTerminal.ART_W = 802
RHM_CombineOEMTerminal.ART_H = 640

local ART_W = 802
local ART_H = 640

-- GIANTS Engine 10 overlays expect LINEAR RGB (sRGB ^ 2.2), NOT raw sRGB!
local function lin(v)
    return math.pow(math.max(0, math.min(1, v)), 2.2)
end

local function hexFill(r, g, b, a)
    return { lin(r / 255), lin(g / 255), lin(b / 255), a or 1.0 }
end

-- Matte charcoal Linear RGB palette calibrated directly to tablet_mini_chassis (#191919 interior)
-- ALL surface fills are opaque (alpha = 1.0) so inset borders NEVER bleed inside cards!
local C_FILL = {
    chassis       = hexFill(34,  34,  34,  1.00),
    chassisBrd    = hexFill(54,  54,  54,  1.00),
    screen        = hexFill(24,  24,  24,  1.00), -- exact neutral RGB565 tablet_mini_chassis interior
    cardBg        = hexFill(21,  21,  21,  1.00), -- #151515 subtle recessed matte card
    cardInner     = hexFill(26,  26,  26,  1.00), -- #1A1A1A profile row
    cardBrd       = hexFill(41,  41,  41,  1.00), -- neutral RGB565 hairline
    btnBg         = hexFill(30,  30,  30,  1.00),
    btnHover      = hexFill(42,  42,  42,  1.00), -- #2A2A2A
    btnBrd        = hexFill(49,  49,  49,  1.00),
    btnHoverBrd   = hexFill(74,  74,  74,  1.00), -- #4A4A4A
    btnDisabledBg = hexFill(22,  22,  22,  1.00), -- flat muted non-clickable surface
    trackBg       = hexFill(16,  16,  16,  1.00), -- recessed groove
    trackEmpty    = hexFill(33,  33,  33,  1.00), -- clearly visible empty track at 0%
    divider       = { 1.0, 1.0, 1.0, 0.08 },
    lime          = hexFill(134, 181, 0,   1.00), -- #86B500
    limeHover     = hexFill(156, 208, 0,   1.00), -- #9CD000
    limeDarkBg    = hexFill(23,  33,  10,  1.00), -- opaque charcoal-olive
    limeDarkHover = hexFill(31,  46,  13,  1.00),
    limeDarkBrd   = hexFill(96,  134, 0,   1.00),
    sweetBand     = { lin(134 / 255), lin(181 / 255), 0.0, 0.25 },
    silverBg      = hexFill(217, 217, 217, 1.00), -- #D9D9D9
    silverBrd     = hexFill(170, 170, 170, 1.00),
    thumbBg       = hexFill(217, 217, 217, 1.00),
    thumbBrd      = hexFill(34,  34,  34,  1.00),
    tickBrd       = hexFill(32,  32,  32,  1.00),
    amber         = hexFill(230, 162, 25,  1.00), -- #E6A219
    amberBg       = hexFill(38,  26,  9,   1.00),
    amberHover    = hexFill(52,  35,  12,  1.00),
    amberBrd      = hexFill(156, 108, 18,  1.00),
    orange        = hexFill(250, 143, 41,  1.00), -- #FA8F29
    red           = hexFill(217, 56,  56,  1.00), -- #D93838
    redBg         = hexFill(44,  17,  17,  1.00),
    redHover      = hexFill(64,  24,  24,  1.00),
    redBrd        = hexFill(132, 42,  42,  1.00),
    closeBg       = hexFill(148, 36,  36,  1.00),
    closeHover    = hexFill(182, 46,  46,  1.00),
    cyan          = hexFill(76,  196, 248, 1.00), -- #4CC4F8
    cyanBadgeBg   = hexFill(18,  30,  38,  1.00),
    ice           = hexFill(107, 223, 255, 1.00), -- #6BDFFF
    graySeg       = hexFill(109, 124, 135, 1.00),
    dotOff        = hexFill(68,  68,  68,  1.00),
    iconWhite     = { 0.94, 0.94, 0.94, 1.00 },
    iconLight     = hexFill(225, 225, 225, 1.00),
    iconDim       = hexFill(128, 134, 140, 1.00),
    iconDark      = hexFill(16,  20,  14,  1.00),
    white         = { 1.0, 1.0, 1.0, 1.0 },
    hoverPillBg   = hexFill(34,  42,  24,  1.00),
}

-- Calibrated text colors (renderText handles gamma natively in FS25)
local C_TXT = {
    white         = { 0.980, 0.980, 0.980, 1.00 },
    text          = { 0.880, 0.880, 0.880, 1.00 },
    dim           = { 0.650, 0.680, 0.720, 1.00 },
    muted         = { 0.490, 0.520, 0.560, 1.00 },
    darkTxt       = { 0.020, 0.020, 0.020, 1.00 },
    lime          = { 0.525, 0.710, 0.000, 1.00 },
    limeBright    = { 0.635, 0.859, 0.000, 1.00 },
    amber         = { 0.902, 0.635, 0.098, 1.00 },
    orange        = { 0.980, 0.561, 0.161, 1.00 },
    red           = { 0.890, 0.300, 0.300, 1.00 },
    cyan          = { 0.420, 0.840, 1.000, 1.00 },
    ice           = { 0.520, 0.890, 1.000, 1.00 },
}

local function tr(key, fallback)
    if g_i18n and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback
end

-- UTF-8-safe character counting, substring and width-based truncation (prevents Cyrillic/CJK byte corruption).
local function utf8CharBounds(s, charCount)
    local len = #s
    local i = 1
    local count = 0
    while i <= len do
        local b = string.byte(s, i)
        if b < 0x80 then i = i + 1
        elseif b < 0xE0 then i = i + 2
        elseif b < 0xF0 then i = i + 3
        else i = i + 4
        end
        count = count + 1
        if charCount ~= nil and count >= charCount then
            return i - 1
        end
    end
    return (charCount ~= nil) and len or count
end

local function utf8Truncate(s, maxChars)
    if not s or maxChars <= 0 then return "" end
    local total = utf8CharBounds(s, nil)
    if total <= maxChars then return s end
    local byteEnd = utf8CharBounds(s, math.max(1, maxChars - 1))
    return string.sub(s, 1, byteEnd) .. "…"
end

local function utf8FitText(s, maxW, fontSize, bold)
    if not s or s == "" or maxW <= 0 then return s or "" end
    if getTextWidth == nil or setTextBold == nil then
        return utf8Truncate(s, 22)
    end
    setTextBold(bold == true)
    if getTextWidth(fontSize, s) <= maxW then
        setTextBold(false)
        return s
    end
    local total = utf8CharBounds(s, nil)
    local lo, hi, best = 1, total, "…"
    while lo <= hi do
        local mid = math.floor((lo + hi) * 0.5)
        local cand = string.sub(s, 1, utf8CharBounds(s, mid)) .. "…"
        if getTextWidth(fontSize, cand) <= maxW then
            best = cand
            lo = mid + 1
        else
            hi = mid - 1
        end
    end
    setTextBold(false)
    return best
end

local function getFactoryBaseValue(memory, p, harvestContext)
    if not memory or not memory.currentCrop or not RHM_CombineSettingsDatabase or not RHM_CombineSettingsDatabase.getFactoryPresetForCrop then
        return nil
    end
    local factory = RHM_CombineSettingsDatabase:getFactoryPresetForCrop(memory.currentCrop, harvestContext)
    if factory and factory[p] ~= nil then
        return factory[p]
    end
    return nil
end

local function oemRect(gui, x, y, w, h)
    local ui = gui.ui
    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local bx = math.floor(ui.x * sw + 0.5) / sw
    local topY = math.floor((ui.y + ui.h) * sh + 0.5) / sh
    local rx = math.floor((bx + (x / ART_W) * ui.w) * sw + 0.5) / sw
    local ry = math.floor((topY - ((y + h) / ART_H) * ui.h) * sh + 0.5) / sh
    local rw = math.max(1 / sw, math.floor(((w / ART_W) * ui.w) * sw + 0.5) / sw)
    local rh = math.max(1 / sh, math.floor(((h / ART_H) * ui.h) * sh + 0.5) / sh)
    return rx, ry, rw, rh
end

-- Rounded 9-slice panel with opaque inset fill (zero wireframe corners, zero border bleed)
local function drawCard(gui, rx, ry, rw, rh, fillCol, brdCol, radiusPx, borderPx)
    local rad = radiusPx or 6
    if brdCol then
        local sw = g_screenWidth or 1920
        local sh = g_screenHeight or 1080
        local px = borderPx or 1
        local bx = px / sw
        local by = px / sh
        gui:drawPanelBackground(rx, ry, rw, rh, brdCol, rad)
        if fillCol and rw > bx * 2 and rh > by * 2 then
            gui:drawPanelBackground(rx + bx, ry + by, rw - bx * 2, rh - by * 2, fillCol, math.max(1, rad - px))
        end
    elseif fillCol then
        gui:drawPanelBackground(rx, ry, rw, rh, fillCol, rad)
    end
end

-- Pixel-snapped stepped capsule bar (zero 9-slice pinch seams, zero allocations, works in any color)
local function drawCapsuleBar(gui, x, y, w, h, color, roundLeft, roundRight)
    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local pxW = 1 / sw
    local pxH = 1 / sh
    local ix = math.floor(x * sw + 0.5)
    local iy = math.floor(y * sh + 0.5)
    local iw = math.max(1, math.floor(w * sw + 0.5))
    local ih = math.max(1, math.floor(h * sh + 0.5))
    local rL = (roundLeft ~= false)
    local rR = (roundRight ~= false)

    if (not rL and not rR) or ih < 5 then
        gui:drawRect(ix * pxW, iy * pxH, iw * pxW, ih * pxH, color)
        return
    end

    if ih >= 16 then
        local l3 = rL and 3 or 0
        local r3 = rR and 3 or 0
        local l2 = rL and 2 or 0
        local r2 = rR and 2 or 0
        local l1 = rL and 1 or 0
        local r1 = rR and 1 or 0
        if iw - l3 - r3 >= 1 then
            local wx = (ix + l3) * pxW
            local ww = (iw - l3 - r3) * pxW
            gui:drawRect(wx, iy * pxH, ww, pxH, color)
            gui:drawRect(wx, (iy + ih - 1) * pxH, ww, pxH, color)
        end
        if iw - l2 - r2 >= 1 then
            local wx = (ix + l2) * pxW
            local ww = (iw - l2 - r2) * pxW
            gui:drawRect(wx, (iy + 1) * pxH, ww, pxH, color)
            gui:drawRect(wx, (iy + ih - 2) * pxH, ww, pxH, color)
        end
        if iw - l1 - r1 >= 1 then
            local wx = (ix + l1) * pxW
            local ww = (iw - l1 - r1) * pxW
            gui:drawRect(wx, (iy + 2) * pxH, ww, pxH, color)
            gui:drawRect(wx, (iy + ih - 3) * pxH, ww, pxH, color)
        end
        gui:drawRect(ix * pxW, (iy + 3) * pxH, iw * pxW, (ih - 6) * pxH, color)
    elseif ih >= 9 then
        local l2 = rL and 2 or 0
        local r2 = rR and 2 or 0
        local l1 = rL and 1 or 0
        local r1 = rR and 1 or 0
        if iw - l2 - r2 >= 1 then
            local wx = (ix + l2) * pxW
            local ww = (iw - l2 - r2) * pxW
            gui:drawRect(wx, iy * pxH, ww, pxH, color)
            gui:drawRect(wx, (iy + ih - 1) * pxH, ww, pxH, color)
        end
        if iw - l1 - r1 >= 1 then
            local wx = (ix + l1) * pxW
            local ww = (iw - l1 - r1) * pxW
            gui:drawRect(wx, (iy + 1) * pxH, ww, pxH, color)
            gui:drawRect(wx, (iy + ih - 2) * pxH, ww, pxH, color)
        end
        gui:drawRect(ix * pxW, (iy + 2) * pxH, iw * pxW, (ih - 4) * pxH, color)
    else
        local l1 = rL and 1 or 0
        local r1 = rR and 1 or 0
        if iw - l1 - r1 >= 1 then
            local wx = (ix + l1) * pxW
            local ww = (iw - l1 - r1) * pxW
            gui:drawRect(wx, iy * pxH, ww, pxH, color)
            gui:drawRect(wx, (iy + ih - 1) * pxH, ww, pxH, color)
        end
        gui:drawRect(ix * pxW, (iy + 1) * pxH, iw * pxW, (ih - 2) * pxH, color)
    end
end

-- Dark-outlined tick marker matching slider_tick's 4px silhouette (zero allocations)
local function drawTickMarker(gui, centerX, barY, barH, fillCol, overArtPx)
    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local pxW = 1 / sw
    local pxH = 1 / sh
    local brdPx = math.max(1, math.floor((gui.ui.w * sw) / ART_W + 0.5))
    local coreW = math.max(2, math.floor((2 * gui.ui.w * sw) / ART_W + 0.5))
    local outW = coreW + brdPx * 2
    local overPx = math.max(1, math.floor(((overArtPx or 3) * gui.ui.h * sh) / ART_H + 0.5))
    local cxPx = math.floor(centerX * sw + 0.5)
    local byPx = math.floor(barY * sh + 0.5)
    local bhPx = math.max(1, math.floor(barH * sh + 0.5))
    local ox = cxPx - math.floor(outW * 0.5)
    local oy = byPx - overPx
    local oh = bhPx + overPx * 2
    gui:drawRect(ox * pxW, oy * pxH, outW * pxW, oh * pxH, C_FILL.tickBrd)
    gui:drawRect((ox + brdPx) * pxW, (oy + brdPx) * pxH, coreW * pxW, (oh - brdPx * 2) * pxH, fillCol)
end

local function drawDivider(gui, x, y, w)
    local lx, ly, lw, lh = oemRect(gui, x, y, w, 2)
    if gui.uiUVs and gui.uiUVs["category_line"] then
        gui:drawUITexture("category_line", lx, ly, lw, lh, C_FILL.white)
    else
        local sx, sy, sw, sh = oemRect(gui, x, y, w, 1)
        gui:drawRect(sx, sy, sw, sh, C_FILL.divider)
    end
end

local function drawTextAt(x, y, size, str, color, align, bold)
    setTextAlignment(align or RenderText.ALIGN_LEFT)
    setTextBold(bold == true)
    local col = color or C_TXT.white
    setTextColor(col[1], col[2], col[3], col[4] or 1.0)
    renderText(x, y, size, tostring(str or ""))
end

-- Normalized height (fScale = gui.ui.h / ART_H = 1 / 1080; NEVER divide by sh!)
local function drawIconCentered(gui, name, cx, cy, szPx, color, fScale)
    if not (gui.iconUVs and gui.iconUVs[name] and gui.iconOverlay) then return end
    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local h = szPx * fScale
    local w = h * (sh / sw)
    gui:drawAtlasIcon(name, cx - w * 0.5, cy - h * 0.5, h, color or C_FILL.iconWhite)
end

local function registerBtn(gui, x, y, w, h, cb)
    table.insert(gui.buttons, { x = x, y = y, w = w, h = h, callback = cb })
end

-- Explicit hoverBg / hoverBrd / hoverTxt so every clickable button reacts cleanly on hover
local function drawOemButton(gui, x, y, w, h, label, cb, bgCol, brdCol, txtCol, fontSizePx, fScale, hoverBg, hoverBrd, hoverTxt, radPx)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    local hov = gui:checkHover(rx, ry, rw, rh)
    local fill = hov and (hoverBg or C_FILL.btnHover) or (bgCol or C_FILL.btnBg)
    local brd = hov and (hoverBrd or brdCol or C_FILL.btnHoverBrd) or (brdCol or C_FILL.btnBrd)
    local fg = hov and (hoverTxt or txtCol or C_TXT.white) or (txtCol or C_TXT.white)
    drawCard(gui, rx, ry, rw, rh, fill, brd, radPx or 5, 1)
    local fs = fontSizePx * fScale
    drawTextAt(rx + rw * 0.5, ry + (rh - fs * 0.72) * 0.5, fs, label, fg, RenderText.ALIGN_CENTER, true)
    registerBtn(gui, rx, ry, rw, rh, cb)
    return rx, ry, rw, rh
end

local function drawStepGlyphBtn(gui, x, y, w, h, isPlus, cb, fScale)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    local hov = gui:checkHover(rx, ry, rw, rh)
    local tex = (hov and gui.uiUVs and gui.uiUVs["btn_step_hover"]) and "btn_step_hover" or "btn_step"
    local gCol = hov and C_FILL.white or C_FILL.iconLight
    if gui.uiUVs and gui.uiUVs[tex] then
        gui:drawUITexture(tex, rx, ry, rw, rh, C_FILL.white)
    else
        drawCard(gui, rx, ry, rw, rh, hov and C_FILL.btnHover or C_FILL.btnBg, hov and C_FILL.btnHoverBrd or C_FILL.btnBrd, 5, 1)
    end
    local gKey = isPlus and "glyph_plus" or "glyph_minus"
    if gui.uiUVs and gui.uiUVs[gKey] then
        local gHpx = isPlus and 9 or 3
        local gx, gy, gw, gh = oemRect(gui, x + (w - 9) * 0.5, y + (h - gHpx) * 0.5, 9, gHpx)
        gui:drawUITexture(gKey, gx, gy, gw, gh, gCol)
    else
        local fs = 14.0 * fScale
        drawTextAt(rx + rw * 0.5, ry + (rh - fs * 0.72) * 0.5, fs, isPlus and "+" or "-", hov and C_TXT.white or C_TXT.text, RenderText.ALIGN_CENTER, true)
    end
    registerBtn(gui, rx, ry, rw, rh, cb)
end

local function drawArrowGlyphBtn(gui, x, y, w, h, isRight, cb, fScale)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    local hov = gui:checkHover(rx, ry, rw, rh)
    local baseKey = isRight and "btn_arrow_right" or "btn_arrow_left"
    local hovKey = baseKey .. "_hover"
    local tex = (hov and gui.uiUVs and gui.uiUVs[hovKey]) and hovKey or baseKey
    local gCol = hov and C_FILL.white or C_FILL.iconLight
    if gui.uiUVs and gui.uiUVs[tex] then
        gui:drawUITexture(tex, rx, ry, rw, rh, C_FILL.white)
    else
        drawCard(gui, rx, ry, rw, rh, hov and C_FILL.btnHover or C_FILL.btnBg, hov and C_FILL.btnHoverBrd or C_FILL.btnBrd, 5, 1)
    end
    local gKey = isRight and "glyph_arrow_right" or "glyph_arrow_left"
    if gui.uiUVs and gui.uiUVs[gKey] then
        local gx, gy, gw, gh = oemRect(gui, x + (w - 9) * 0.5, y + (h - 9) * 0.5, 9, 9)
        gui:drawUITexture(gKey, gx, gy, gw, gh, gCol)
    else
        local fs = 12.5 * fScale
        drawTextAt(rx + rw * 0.5, ry + (rh - fs * 0.72) * 0.5, fs, isRight and ">" or "<", hov and C_TXT.white or C_TXT.text, RenderText.ALIGN_CENTER, true)
    end
    registerBtn(gui, rx, ry, rw, rh, cb)
end

local function drawCloseBtn(gui, x, y, w, h, cb, fScale)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    local hov = gui:checkHover(rx, ry, rw, rh)
    local tex = (hov and gui.uiUVs and gui.uiUVs["btn_close_hover"]) and "btn_close_hover" or "btn_close"
    if gui.uiUVs and gui.uiUVs[tex] then
        gui:drawUITexture(tex, rx, ry, rw, rh, C_FILL.white)
    else
        drawCard(gui, rx, ry, rw, rh, hov and C_FILL.closeHover or C_FILL.closeBg, C_FILL.redBrd, 5, 1)
    end
    if gui.uiUVs and gui.uiUVs["glyph_close"] then
        local gx, gy, gw, gh = oemRect(gui, x + (w - 8) * 0.5, y + (h - 8) * 0.5, 8, 8)
        gui:drawUITexture("glyph_close", gx, gy, gw, gh, C_FILL.white)
    else
        local fs = 11.5 * fScale
        drawTextAt(rx + rw * 0.5, ry + (rh - fs * 0.72) * 0.5, fs, "X", C_TXT.white, RenderText.ALIGN_CENTER, true)
    end
    registerBtn(gui, rx, ry, rw, rh, cb)
end

-- Interactive draggable metallic slider wired directly into gui.sliders (NO green zones; single neutral Base tick).
local function drawInteractiveSlider(gui, x, y, w, param, val, baseTickVal, advDir, fScale)
    local trackH = 10
    local thumbW = 10
    local thumbH = 20
    local isLoad = (param == "targetEngineLoad")

    local tX, tY, tW, tH = oemRect(gui, x, y, w, trackH)
    local isDraggingThis = (gui.draggingSlider ~= nil and gui.draggingSlider.param == param)
    local fillRatio
    if isDraggingThis and gui.draggingSliderRatio ~= nil then
        fillRatio = gui.draggingSliderRatio
    else
        fillRatio = isLoad and ((val - 70) / 30.0) or (val / 100.0)
    end
    fillRatio = math.max(0.0, math.min(1.0, fillRatio))

    local thLeftArt = x + (fillRatio * w) - (thumbW * 0.5)
    local thTopArt = y + (trackH - thumbH) * 0.5
    local thX, thY, thW, thH = oemRect(gui, thLeftArt, thTopArt, thumbW, thumbH)

    local isSliderActive = isDraggingThis
        or gui:checkHover(tX, tY - 0.005, tW, tH + 0.010)
        or gui:checkHover(thX, thY, thW, thH)

    local trackTex = (isSliderActive and gui.uiUVs and gui.uiUVs["slider_track_std_hover"]) and "slider_track_std_hover" or "slider_track_std"
    if gui.uiUVs and gui.uiUVs[trackTex] then
        gui:drawUITexture(trackTex, tX, tY, tW, tH, C_FILL.white)
    else
        drawCapsuleBar(gui, tX, tY, tW, tH, C_FILL.trackBg, true, true)
    end

    local hasAdvice = (advDir ~= nil and advDir ~= 0)
    local fillPx = fillRatio * (w - 2)
    if fillPx >= 1.0 then
        local fx, fy, fw, fh = oemRect(gui, x + 1, y + 1, math.max(2, fillPx), 8)
        drawCapsuleBar(gui, fx, fy, fw, fh, (hasAdvice and not isLoad) and C_FILL.amber or C_FILL.lime, true, true)
    end

    -- Subtle single neutral Factory Base tick marker
    if (not isLoad) and baseTickVal ~= nil then
        local bR = math.max(0.02, math.min(0.98, baseTickVal / 100.0))
        drawTickMarker(gui, tX + bR * tW, tY, tH, C_FILL.iconDim, 3)
    end

    local thumbTex = (isSliderActive and gui.uiUVs and gui.uiUVs["slider_thumb_hover"]) and "slider_thumb_hover" or "slider_thumb"
    if gui.uiUVs and gui.uiUVs[thumbTex] then
        gui:drawUITexture(thumbTex, thX, thY, thW, thH, C_FILL.white)
    else
        drawCard(gui, thX, thY, thW, thH, isSliderActive and C_FILL.white or C_FILL.thumbBg, C_FILL.thumbBrd, 4, 1)
    end

    if isDraggingThis then
        gui.draggingSlider.trackX = tX
        gui.draggingSlider.trackW = tW
    end
    table.insert(gui.sliders, {
        x = tX - thW * 0.5,
        y = thY - 0.004,
        w = tW + thW,
        h = thH + 0.008,
        trackX = tX,
        trackW = tW,
        param = param,
    })
end

-- Canonical Separation-first order for Grain combines (Concave, Rotor, Fan, Upper Sieve, Lower Sieve)
local GRAIN_ORDER = { "feeder", "rotor", "fan", "upperSieve", "lowerSieve" }
local function orderParamsForDisplay(machineType, activeParams)
    if machineType ~= "grain" or not activeParams then
        return activeParams
    end
    local present = {}
    for _, p in ipairs(activeParams) do
        present[p] = true
    end
    local ordered = {}
    for _, p in ipairs(GRAIN_ORDER) do
        if present[p] then
            table.insert(ordered, p)
            present[p] = nil
        end
    end
    for _, p in ipairs(activeParams) do
        if present[p] then
            table.insert(ordered, p)
        end
    end
    return ordered
end

local function getMechIconName(machineType, param)
    if machineType == "grain" then
        if param == "feeder" or param == "concave" then return "mech_concave" end
        if param == "rotor" then return "tab_special" end
        if param == "fan" then return "mech_fan" end
        if param == "upperSieve" then return "mech_chaffer" end
        if param == "lowerSieve" then return "mech_sieve" end
    elseif machineType == "forage" or machineType == "root" or machineType == "cotton" or machineType == "grape" or machineType == "olive" then
        if param == "rotor" then return "tab_special" end
        if param == "feeder" then return "mech_feedrolls" end
        if param == "fan" then return "mech_fan" end
    end
    return "tab_special"
end

local function getParamShortSub(machineType, param)
    if machineType == "forage" then
        if param == "rotor" then return tr("rhm_ui_sub_forage_drum", "Chopping Drum RPM") end
        if param == "feeder" then return tr("rhm_ui_sub_forage_feeder", "Feed Rolls Velocity") end
        if param == "fan" then return tr("rhm_ui_sub_forage_blower", "Accelerator RPM") end
    elseif machineType == "root" then
        if param == "rotor" then return tr("rhm_ui_sub_root_roller", "Cleaning Roller RPM") end
        if param == "feeder" then return tr("rhm_ui_sub_root_feeder", "Intake Web Speed") end
        if param == "fan" then return tr("rhm_ui_sub_root_blower", "Cleaning Blower") end
    elseif machineType == "cotton" then
        if param == "rotor" then return tr("rhm_ui_sub_cotton_spindle", "Spindle Drum RPM") end
        if param == "feeder" then return tr("rhm_ui_sub_cotton_doffer", "Doffer Drum RPM") end
        if param == "fan" then return tr("rhm_ui_sub_cotton_fan", "Air Duct Blower RPM") end
    elseif machineType == "grape" then
        if param == "rotor" then return tr("rhm_ui_grape_shaker", "Shaker Rods") end
        if param == "feeder" then return tr("rhm_ui_grape_conveyor", "Bucket Conveyor") end
        if param == "fan" then return tr("rhm_ui_grape_fan", "Extractor Fans") end
    elseif machineType == "olive" then
        if param == "rotor" then return tr("rhm_ui_olive_shaker", "Shaker Beaters") end
        if param == "feeder" then return tr("rhm_ui_grape_conveyor", "Bucket Conveyor") end
        if param == "fan" then return tr("rhm_ui_grape_fan", "Extractor Fans") end
    end
    return tr("rhm_ui_sub_mechanical_calib", "Mechanical")
end

local function getProcessLabel(machineType)
    if machineType == "forage" then return tr("rhm_oem_proc_forage", "Chopping") end
    if machineType == "root" then return tr("rhm_oem_proc_root", "Separation") end
    if machineType == "cotton" then return tr("rhm_oem_proc_cotton", "Spindles") end
    if machineType == "grape" then return tr("rhm_oem_proc_grape", "Shaking") end
    if machineType == "olive" then return tr("rhm_oem_proc_olive", "Beaters") end
    return tr("rhm_oem_proc_grain", "Threshing")
end

local function getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local enabled = not (settings and settings.enableMoisture == false)
    if not enabled then
        return false, 0, 14.5, 0, "grain", "optimal", tr("rhm_probe_disabled_badge", "OFF"), C_TXT.dim, C_FILL.iconDim, C_FILL.btnDisabledBg
    end
    if isStrictTier and (packageLevel or 1) < 3 then
        return false, 0, 14.5, 0, "grain", "optimal", "-- [T3]", C_TXT.dim, C_FILL.iconDim, C_FILL.btnDisabledBg
    end
    local d = spec and spec.data
    local val = (d and d.moisture) or 0
    local limit = (d and d.moistureLimit and d.moistureLimit > 0) and d.moistureLimit or 14.5
    local minDry = (d and d.moistureMinDry) or 0
    local mode = (d and d.moistureMode) or ((machineType == "root") and "soil" or "grain")
    local cropName = (spec and spec.combineMemory and spec.combineMemory.currentCrop) or nil
    if cropName ~= nil and cropName ~= "" then
        local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
        local prof = (mSys and mSys.resolveCropProfile) and mSys:resolveCropProfile(cropName, machineType, false) or nil
        if prof ~= nil then
            if (minDry <= 0.01 and (prof.minDry or 0) > 0.01) or (spec and spec._lastThresholdCrop ~= cropName) then
                local pLim = prof.limit or limit
                local pMinDry = prof.minDry or 0.0
                if RHM_MoistureAdapter and RHM_MoistureAdapter.getMoistureSourceMode and RHM_MoistureAdapter.getMoistureSourceMode() == 2
                    and (prof.mode or mode) ~= "soil" and (prof.mode or mode) ~= "forage"
                    and RHM_MoistureAdapter.getCropMoistureLimit then
                    local extLim = RHM_MoistureAdapter.getCropMoistureLimit(cropName, nil, machineType, false)
                    if extLim ~= nil and extLim > 0 then
                        pLim = extLim
                        if pMinDry > 0 and pMinDry >= (extLim - 1.5) then
                            pMinDry = (extLim >= 6.5) and math.max(0.0, extLim - 2.5) or 0.0
                        end
                    end
                end
                limit = pLim
                minDry = pMinDry
                if prof.mode ~= nil then mode = prof.mode end
            end
        end
    end
    local soilState = (d and d.soilState) or "optimal"
    local unit = (mode == "soil") and ((soilState == "frozen") and "ICE" or "SOIL") or "H2O"
    if val <= 0.1 then
        return true, 0, limit, minDry, mode, soilState, "-- " .. unit, C_TXT.dim, C_FILL.iconDim, C_FILL.btnDisabledBg
    end
    local tCol, fCol, badgeBg = C_TXT.cyan, C_FILL.cyan, C_FILL.cyanBadgeBg
    local lbl = tr("rhm_oem_status_opt", "OPTIMAL")
    if mode == "soil" and soilState == "frozen" then
        tCol, fCol, badgeBg = C_TXT.ice, C_FILL.ice, C_FILL.cyanBadgeBg
        lbl = tr("rhm_oem_status_frozen", "FROZEN")
    elseif mode == "soil" and val > limit + 6.0 then
        tCol, fCol, badgeBg = C_TXT.red, C_FILL.red, C_FILL.redBg
        lbl = tr("rhm_oem_status_mud", "MUD")
    elseif val > limit + 4.0 then
        tCol, fCol, badgeBg = C_TXT.red, C_FILL.red, C_FILL.redBg
        lbl = tr("rhm_oem_status_wet", "WET")
    elseif val > limit then
        tCol, fCol, badgeBg = C_TXT.amber, C_FILL.amber, C_FILL.amberBg
        lbl = (mode == "soil") and tr("rhm_oem_status_sticky", "STICKY") or tr("rhm_oem_status_damp", "DAMP")
    elseif minDry > 0 and val < minDry then
        tCol, fCol, badgeBg = C_TXT.orange, C_FILL.orange, C_FILL.amberBg
        lbl = (mode == "soil") and tr("rhm_oem_status_clods", "DRY CLODS") or tr("rhm_oem_status_dry", "OVER-DRY")
    end
    return true, val, limit, minDry, mode, soilState, lbl, tCol, fCol, badgeBg
end

local function formatParamPhys(machineType, param, val)
    if param == "targetEngineLoad" then
        return string.format("%d%%", val or 90)
    end
    if RHM_UnitConverter and RHM_UnitConverter.formatSetting then
        return RHM_UnitConverter.formatSetting(param, val or 50, machineType)
    end
    return string.format("%d%%", val or 50)
end

local function getClockAndTempStr()
    local clockStr = "--:--"
    if g_currentMission and g_currentMission.environment and g_currentMission.environment.dayTime then
        local totalMin = math.floor((g_currentMission.environment.dayTime / 60000) + 0.5) % 1440
        local hh = math.floor(totalMin / 60)
        local mm = totalMin % 60
        clockStr = string.format("%02d:%02d", hh, mm)
    end
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local tempC = (mSys and mSys.lastTempC) or nil
    if tempC ~= nil then
        local sign = (tempC > 0) and "+" or ""
        return string.format("%s · %s%.0f°C", clockStr, sign, tempC), tempC
    end
    return clockStr, 18.0
end

local function getCropHasWindrow(memory, spec)
    local crop = memory and memory.currentCrop
    if not crop or not g_fruitTypeManager then return false end
    local ft = g_fruitTypeManager:getFruitTypeByName(crop)
    if not ft and spec and spec.lastFruitType and g_fruitTypeManager.getFruitTypeByIndex then
        ft = g_fruitTypeManager:getFruitTypeByIndex(spec.lastFruitType)
    end
    return ft ~= nil and ft.hasWindrow == true
end

local function getCachedForecast(gui, vehicle, cropName, machineType, isPickup, curPct, limitPct)
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    if not (mSys and mSys.getHarvestWindowForecast and vehicle) then return nil end
    local now = g_time or 0
    local key = tostring(cropName or "") .. ":" .. tostring(machineType or "") .. ":" .. (isPickup and "1" or "0")
    if gui._oemForecastCache and gui._oemForecastKey == key and (now - (gui._oemForecastTime or 0)) < 2500 then
        return gui._oemForecastCache
    end
    local vx, _, vz = 0, 0, 0
    if vehicle.rootNode and getWorldTranslation then
        vx, _, vz = getWorldTranslation(vehicle.rootNode)
    end
    gui._oemForecastCache = mSys:getHarvestWindowForecast(vx, vz, cropName, machineType, isPickup, curPct, limitPct)
    gui._oemForecastKey = key
    gui._oemForecastTime = now
    return gui._oemForecastCache
end

local function formatForecastText(fc)
    if not fc then return tr("rhm_oem_fc_unavailable", "No forecast data") end
    if fc.status == "OPTIMAL" then
        return tr("rhm_oem_fc_optimal", "Ready to harvest")
    elseif fc.status == "RAINING" then
        return tr("rhm_oem_fc_raining", "Raining now")
    elseif fc.status == "RAIN_SOON" and fc.nextRainInHours then
        return string.format("%s %.1f h", tr("rhm_oem_fc_rain_in", "Rain in"), fc.nextRainInHours)
    elseif fc.status == "FROZEN" then
        if fc.hoursUntilDry then
            return string.format("%s ~%02d:%02d (%.1f h)", tr("rhm_probe_fc_frozen", "Frozen - wait for thaw"),
                math.floor(fc.dryAtHour or 0), math.floor(((fc.dryAtHour or 0) % 1) * 60), fc.hoursUntilDry)
        end
        return tr("rhm_probe_fc_frozen", "Frozen - wait for thaw")
    elseif fc.status == "OVERDRY" then
        if fc.hoursUntilDry then
            return string.format("%s ~%02d:%02d (%.1f h)", tr("rhm_probe_fc_overdry", "Over-dry - wait for dew"),
                math.floor(fc.dryAtHour or 0), math.floor(((fc.dryAtHour or 0) % 1) * 60), fc.hoursUntilDry)
        end
        return tr("rhm_probe_fc_overdry", "Over-dry - wait for dew")
    elseif fc.hoursUntilDry then
        return string.format("%s ~%02d:%02d (%.1f h)", tr("rhm_probe_fc_safe_at", "Optimal at"),
            math.floor(fc.dryAtHour or 0), math.floor(((fc.dryAtHour or 0) % 1) * 60), fc.hoursUntilDry)
    end
    return tr("rhm_oem_status_damp", "DAMP")
end

local function computeLossSummary(gui, spec, memory, harvestContext, machineType)
    local settings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local isCropLossDisabled = (settings and settings.enableCropLoss == false)
    local isWearLossDisabled = (settings and settings.enableWearLoss == false)
    local diffLoss = (settings and settings.difficultyLoss) or 2
    local isArcadeLoss = (diffLoss == 1)
    local envLossMult = (diffLoss == 3) and 1.35 or 1.0
    local isLossNA = (machineType == "forage" or machineType == "cotton" or isCropLossDisabled)

    local effPenalty, lossPenalty = 0, 0
    if memory and memory.currentCrop then
        effPenalty, lossPenalty = memory:checkSettingsForCrop(memory.currentCrop, harvestContext)
    end
    if settings and settings.difficultyMotor == 1 then effPenalty = 0 end
    if isCropLossDisabled or isArcadeLoss then lossPenalty = 0 end
    local effVal = math.max(0, 100.0 - math.max(0, effPenalty))
    local calibLoss = math.min(30.0, math.max(0, lossPenalty) * (isArcadeLoss and 0 or envLossMult))
    local wearLoss = 0
    local moistureLoss = 0
    local loadLoss = 0
    local slopeLoss = 0
    if not isLossNA and spec and spec.loadCalculator and gui.activeVehicle then
        if (not isWearLossDisabled) and (not isArcadeLoss) then
            wearLoss = spec.loadCalculator:calculateWearLoss(gui.activeVehicle) or 0
        end
        if (not isArcadeLoss) and spec.loadCalculator.computeMoistureLossPct then
            local liveClogRisk = (memory and memory.settingsClogRisk) or 0.0
            moistureLoss = math.min(13.5, (spec.loadCalculator:computeMoistureLossPct(
                gui.activeVehicle, calibLoss, liveClogRisk, harvestContext) or 0) * envLossMult)
        end
    end
    if not isLossNA and not isArcadeLoss then
        local lc = spec and spec.loadCalculator
        local dSpec = spec and spec.data
        local isServer = (not gui.activeVehicle) or (gui.activeVehicle.isServer ~= false)
        if isServer and lc then
            loadLoss = math.max(0, lc.baseLoss or 0)
            slopeLoss = math.max(0, lc.slopeLoss or 0)
        elseif dSpec and (dSpec.cropLoss or 0) > 0.001 then
            loadLoss = math.max(0, (dSpec.cropLoss or 0) - (calibLoss + moistureLoss + wearLoss))
        end
    end
    local envLoss = moistureLoss + slopeLoss
    local total = isLossNA and 0 or math.min(50.0, calibLoss + loadLoss + envLoss + wearLoss)
    local grade = "A"
    local gradeTxt = C_TXT.limeBright
    if total > 3.0 then
        grade = "D"; gradeTxt = C_TXT.red
    elseif total > 1.5 then
        grade = "C"; gradeTxt = C_TXT.orange
    elseif total > 0.6 then
        grade = "B"; gradeTxt = C_TXT.amber
    end
    return isLossNA, effVal, calibLoss, envLoss, wearLoss, total, grade, gradeTxt, loadLoss, slopeLoss
end

local function getDiagForTier(memory, harvestContext, packageLevel)
    local diag = (memory and memory.getSubsystemDiagnostics and memory:getSubsystemDiagnostics(memory.currentCrop, harvestContext)) or nil
    if not diag or (packageLevel or 1) < 2 then
        return nil, 0, nil, 0
    end
    if (packageLevel or 1) >= 3 then
        return diag.sepStatus, diag.sepSeverity or 0, diag.clnStatus, diag.clnSeverity or 0
    end
    local sSev = diag.sepSeverity or 0
    local cSev = diag.clnSeverity or 0
    local sTxt = (sSev > 0) and tr("rhm_diag_sep_warn_t2", "CHECK SEPARATION") or diag.sepStatus
    local cTxt = (cSev > 0) and tr("rhm_diag_cln_warn_t2", "CHECK CLEANING") or diag.clnStatus
    return sTxt, sSev, cTxt, cSev
end

local function drawLockScreen(gui, title, desc, fScale)
    local bx, by, bw, bh = oemRect(gui, 16, 68, 770, 484)
    drawCard(gui, bx, by, bw, bh, C_FILL.cardBg, nil, 6)
    drawIconCentered(gui, "tab_upgrades", bx + bw * 0.5, by + bh * 0.62, 54, C_FILL.lime, fScale)
    drawTextAt(bx + bw * 0.5, by + bh * 0.44, 17 * fScale, title, C_TXT.white, RenderText.ALIGN_CENTER, true)
    drawTextAt(bx + bw * 0.5, by + bh * 0.36, 12 * fScale, desc, C_TXT.dim, RenderText.ALIGN_CENTER, false)
end

-- Helper for toggle button with left label and crisp right status pill (supports live override text/colors)
local function drawToggleButton(gui, x, y, w, h, label, isEnabled, isOn, cb, fScale, pillTextOvr, pillBgOvr, pillBrdOvr, pillTxtOvr)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    if not isEnabled then
        drawCard(gui, rx, ry, rw, rh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 5, 1)
        drawTextAt(rx + rw * 0.06, ry + (rh - 10.2 * fScale * 0.72) * 0.5, 10.2 * fScale, label, C_TXT.muted, RenderText.ALIGN_LEFT, true)
        local offLbl = pillTextOvr or "T4"
        drawTextAt(rx + rw * 0.93, ry + (rh - 9.0 * fScale * 0.72) * 0.5, 9.0 * fScale, offLbl, C_TXT.muted, RenderText.ALIGN_RIGHT, true)
        return
    end

    local hov = gui:checkHover(rx, ry, rw, rh)
    drawCard(gui, rx, ry, rw, rh, hov and C_FILL.btnHover or C_FILL.btnBg, hov and C_FILL.btnHoverBrd or C_FILL.btnBrd, 5, 1)
    drawTextAt(rx + rw * 0.06, ry + (rh - 10.2 * fScale * 0.72) * 0.5, 10.2 * fScale, label, hov and C_TXT.white or C_TXT.text, RenderText.ALIGN_LEFT, true)

    local pillW = 42
    local pillH = 18
    local px, py, pw, ph = oemRect(gui, x + w - pillW - 7, y + (h - pillH) * 0.5, pillW, pillH)
    local pBg = pillBgOvr or (isOn and C_FILL.limeDarkBg or C_FILL.trackBg)
    local pBrd = pillBrdOvr or (isOn and C_FILL.limeDarkBrd or C_FILL.cardBrd)
    local pTxtCol = pillTxtOvr or (isOn and C_TXT.limeBright or C_TXT.dim)
    local pTxt = pillTextOvr or (isOn and "ON" or "OFF")
    drawCard(gui, px, py, pw, ph, pBg, pBrd, 4, 1)
    drawTextAt(px + pw * 0.5, py + (ph - 8.4 * fScale * 0.72) * 0.5, 8.4 * fScale, pTxt, pTxtCol, RenderText.ALIGN_CENTER, true)

    registerBtn(gui, rx, ry, rw, rh, cb)
end

-- Checks if Auto-Trim is actively converging toward the strategy target (respects +-2% deadband).
local function isAutoTrimAdjusting(memory, orderedParams, harvestContext)
    if not (memory and memory.playerAutoTrim == true) then
        return false
    end
    if memory.isAutoTrimAdjusting then
        return memory:isAutoTrimAdjusting(memory.currentCrop, harvestContext)
    end
    return false
end

-- ──────────────────────────────────────────────────────────────────────────────
-- HEADER (directly on tablet_mini_chassis #191919, zero outer box/border!)
-- ──────────────────────────────────────────────────────────────────────────────
local function drawHeader(gui, packageLevel, fScale)
    local nx0, ny0, nw0, nh0 = oemRect(gui, 22, 28, 8, 16)
    if gui.uiUVs and gui.uiUVs["category_notch"] then
        gui:drawUITexture("category_notch", nx0, ny0, nw0, nh0, C_FILL.white)
    else
        drawCard(gui, nx0, ny0, nw0, nh0, C_FILL.lime, nil, 3)
    end

    local fsTitle = 13.0 * fScale
    local tx, ty, _, th = oemRect(gui, 36, 14, 180, 44)
    drawTextAt(tx, ty + (th - fsTitle * 0.72) * 0.5, fsTitle, "REALISTIC HARVESTING", C_TXT.white, RenderText.ALIGN_LEFT, true)

    local verStr = "v" .. ((RHM_Api and RHM_Api.VERSION) or "1.6.6.0-beta-4")
    local vx, vy, vw, vh = oemRect(gui, 212, 25, 96, 22)
    drawCard(gui, vx, vy, vw, vh, C_FILL.limeDarkBg, nil, 4)
    drawTextAt(vx + vw * 0.5, vy + (vh - 9.2 * fScale * 0.72) * 0.5, 9.2 * fScale, verStr, C_TXT.limeBright, RenderText.ALIGN_CENTER, true)

    local sx0, sy0, sw0, sh0 = oemRect(gui, 316, 25, 1, 22)
    gui:drawRect(sx0, sy0, sw0, sh0, C_FILL.divider)

    local vehName = (gui.activeVehicle and gui.activeVehicle.getFullName and gui.activeVehicle:getFullName()) or "COMBINE"
    local nx, ny, nw, nh = oemRect(gui, 326, 14, 166, 44)
    drawTextAt(nx, ny + (nh - 11.0 * fScale * 0.72) * 0.5, 11.0 * fScale, utf8FitText(string.upper(vehName), nw, 11.0 * fScale, true), C_TXT.text, RenderText.ALIGN_LEFT, true)

    local clockTempStr = getClockAndTempStr()
    local cx, cy, cw, ch = oemRect(gui, 496, 25, 92, 22)
    drawTextAt(cx + cw * 0.5, cy + (ch - 9.6 * fScale * 0.72) * 0.5, 9.6 * fScale, clockTempStr, C_TXT.dim, RenderText.ALIGN_CENTER, true)

    local tTxt = (packageLevel >= 4) and C_TXT.limeBright or ((packageLevel == 3) and C_TXT.cyan or ((packageLevel == 2) and C_TXT.amber or C_TXT.dim))
    local tBg = (packageLevel >= 4) and C_FILL.limeDarkBg or ((packageLevel == 3) and C_FILL.cyanBadgeBg or ((packageLevel == 2) and C_FILL.amberBg or C_FILL.btnDisabledBg))
    local txp, typ, twp, thp = oemRect(gui, 594, 25, 62, 22)
    drawCard(gui, txp, typ, twp, thp, tBg, nil, 4)
    drawTextAt(txp + twp * 0.5, typ + (thp - 9.5 * fScale * 0.72) * 0.5, 9.5 * fScale, string.format("TIER %d", packageLevel), tTxt, RenderText.ALIGN_CENTER, true)

    -- Unstretched native Classic proportions: arrows 26x22, close 37x22
    drawArrowGlyphBtn(gui, 668, 25, 26, 22, false, function()
        gui.oemTab = ((gui.oemTab or 1) - 2) % 4 + 1
    end, fScale)
    drawArrowGlyphBtn(gui, 698, 25, 26, 22, true, function()
        gui.oemTab = (gui.oemTab or 1) % 4 + 1
    end, fScale)
    drawCloseBtn(gui, 738, 25, 37, 22, function()
        gui:close()
    end, fScale)

    drawDivider(gui, 18, 58, 766)
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 1: HARVEST (ЖНИВА)
-- ──────────────────────────────────────────────────────────────────────────────
local function drawRunTab(gui, spec, memory, orderedParams, machineType, packageLevel, cachedCropSettings, harvestContext, isStrictTier, fScale)
    local hasT3 = (not isStrictTier) or (packageLevel >= 3)
    local hasT2 = (not isStrictTier) or (packageLevel >= 2)
    local d = (spec and spec.data) or {}
    local v = gui.activeVehicle
    local lc = spec and spec.loadCalculator
    local trip = spec and spec.trip

    -- Left Top Card: Field, Width, HP, Crop Selector (16, 68, 379, 86)
    local lx1, ly1, lw1, lh1 = oemRect(gui, 16, 68, 379, 86)
    drawCard(gui, lx1, ly1, lw1, lh1, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local fieldId = (trip and trip.fieldId) or 0
    local fieldLabel = (fieldId > 0) and string.format("%s #%d", tr("rhm_oem_field", "Field"), fieldId) or tr("rhm_oem_no_field", "Field --")
    local width = gui:getCutterWorkingWidth(v)
    local widthStr = (width > 0) and string.format("%.1fm", width) or "--"
    local effHp = (d.effectiveHp and d.effectiveHp > 0 and d.effectiveHp)
        or (lc and lc.lastEffectiveHp and lc.lastEffectiveHp > 0 and lc.lastEffectiveHp)
        or (lc and lc.getEnginePowerHp and v and lc:getEnginePowerHp(v)) or 0
    local hpStr = (effHp > 0) and string.format("%.0f HP", effHp) or "--"

    drawTextAt(lx1 + lw1 * 0.045, ly1 + lh1 * 0.68, 11.5 * fScale, fieldLabel, C_TXT.limeBright, RenderText.ALIGN_LEFT, true)
    drawTextAt(lx1 + lw1 * 0.955, ly1 + lh1 * 0.68, 10.5 * fScale, widthStr .. " · " .. hpStr, C_TXT.dim, RenderText.ALIGN_RIGHT, true)

    drawTextAt(lx1 + lw1 * 0.045, ly1 + lh1 * 0.25, 10.5 * fScale, tr("rhm_oem_crop", "Crop"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawArrowGlyphBtn(gui, 184, 116, 26, 22, false, function() gui:cycleCrop(-1) end, fScale)
    local cropName = (memory and memory.currentCrop) or "--"
    if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropDisplayName and memory and memory.currentCrop then
        cropName = RHM_CombineSettingsDatabase:getCropDisplayName(memory.currentCrop)
    end
    local cbx, cby, cbw, cbh = oemRect(gui, 214, 114, 138, 26)
    drawCard(gui, cbx, cby, cbw, cbh, C_FILL.btnBg, nil, 5)
    drawTextAt(cbx + cbw * 0.5, cby + (cbh - 11.2 * fScale * 0.72) * 0.5, 11.2 * fScale, cropName, C_TXT.white, RenderText.ALIGN_CENTER, true)
    drawArrowGlyphBtn(gui, 356, 116, 26, 22, true, function() gui:cycleCrop(1) end, fScale)

    -- Left Bottom Card: Pure Read-Only Settings Snapshot + Residue Strip (16, 164, 379, 388)
    local lx2, ly2, lw2, lh2 = oemRect(gui, 16, 164, 379, 388)
    drawCard(gui, lx2, ly2, lw2, lh2, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    drawTextAt(lx2 + lw2 * 0.045, ly2 + lh2 * 0.918, 10.2 * fScale, string.upper(tr("rhm_oem_quick_settings", "CURRENT SETTINGS")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    do
        local ex, ey, ew, eh = oemRect(gui, 302, 173, 80, 22)
        local hov = gui:checkHover(ex, ey, ew, eh)
        if hov then
            drawCard(gui, ex, ey, ew, eh, C_FILL.hoverPillBg, nil, 4)
        end
        drawTextAt(ex + ew * 0.5, ey + (eh - 10.2 * fScale * 0.72) * 0.5, 10.2 * fScale, tr("rhm_oem_edit", "Edit >"), hov and C_TXT.white or C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
        registerBtn(gui, ex, ey, ew, eh, function() gui.oemTab = 2 end)
    end

    local divx, divy, divw, divh = oemRect(gui, 28, 203, 355, 1)
    gui:drawRect(divx, divy, divw, divh, C_FILL.divider)

    local nParams = #orderedParams
    local rowStep = (nParams <= 3) and 82 or 52
    local rowStart = (nParams <= 3) and 220 or 216
    local showAdvisorTab1 = ((not isStrictTier) or (packageLevel >= 3)) and (memory ~= nil and memory.computeAdvisorHints ~= nil)
    local advTab1 = showAdvisorTab1 and memory:computeAdvisorHints(memory.currentCrop, harvestContext) or nil

    for idx, p in ipairs(orderedParams) do
        local ryTop = rowStart + (idx - 1) * rowStep
        local val = (memory and memory.currentSettings and memory.currentSettings[p]) or 50
        local pKey = RHM_CombineSettingsDatabase:getParamLabel(machineType, p)
        local pLbl = tr(pKey, p)
        local physStr = formatParamPhys(machineType, p, val)
        local advDir = (advTab1 and advTab1.dirs and advTab1.dirs[p]) or 0

        -- Pure read-only telemetry row (NO hover highlight, NO click action)
        local rowH = (nParams <= 3) and 64 or 42
        local rx, ry, rw, rh = oemRect(gui, 26, ryTop, 359, rowH)

        drawIconCentered(gui, getMechIconName(machineType, p), rx + (20 / 359) * rw, ry + rh * 0.5, 22, C_FILL.iconLight, fScale)
        if nParams <= 3 then
            drawTextAt(rx + (44 / 359) * rw, ry + rh * 0.56, 11.5 * fScale, pLbl, C_TXT.white, RenderText.ALIGN_LEFT, true)
            local subTxt = getParamShortSub(machineType, p)
            drawTextAt(rx + (44 / 359) * rw, ry + rh * 0.22, 9.5 * fScale, subTxt, C_TXT.dim, RenderText.ALIGN_LEFT, false)
        else
            drawTextAt(rx + (44 / 359) * rw, ry + (rh - 11.0 * fScale * 0.72) * 0.5, 11.0 * fScale, pLbl, C_TXT.text, RenderText.ALIGN_LEFT, true)
        end

        local pbx, pby, pbw, pbh = oemRect(gui, 264, ryTop + ((nParams <= 3) and 20 or 9), 90, 24)
        drawCard(gui, pbx, pby, pbw, pbh, C_FILL.silverBg, C_FILL.silverBrd, 4, 1)
        drawTextAt(pbx + pbw * 0.5, pby + (pbh - 11.8 * fScale * 0.72) * 0.5, 11.8 * fScale, physStr, C_TXT.darkTxt, RenderText.ALIGN_CENTER, true)

        if advDir ~= 0 then
            local ax, ay, aw, ah = oemRect(gui, 361, ryTop + ((nParams <= 3) and 23 or 12), 18, 18)
            drawCard(gui, ax, ay, aw, ah, (advDir > 0) and C_FILL.cyanBadgeBg or C_FILL.amberBg, (advDir > 0) and C_FILL.cyan or C_FILL.amberBrd, 4, 1)
            drawTextAt(ax + aw * 0.5, ay + (ah - 11.5 * fScale * 0.72) * 0.5, 11.5 * fScale, (advDir > 0) and "+" or "-", (advDir > 0) and C_TXT.cyan or C_TXT.amber, RenderText.ALIGN_CENTER, true)
        else
            local dx, dy, dw, dh = oemRect(gui, 365, ryTop + ((nParams <= 3) and 27 or 16), 10, 10)
            drawCard(gui, dx, dy, dw, dh, showAdvisorTab1 and C_FILL.lime or C_FILL.dotOff, nil, 5)
        end
    end

    -- Bottom residue / mode strip
    local sdivx, sdivy, sdivw, sdivh = oemRect(gui, 28, 492, 355, 1)
    gui:drawRect(sdivx, sdivy, sdivw, sdivh, C_FILL.divider)
    local scx, scy, scw, sch = oemRect(gui, 28, 504, 355, 36)
    drawIconCentered(gui, (machineType == "grain") and "mech_chopper" or "tab_special", scx + (14 / 355) * scw, scy + sch * 0.5, 20, C_FILL.iconLight, fScale)

    if machineType == "grain" then
        drawTextAt(scx + (32 / 355) * scw, scy + (sch - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, tr("rhm_oem_straw", "Residue"), C_TXT.dim, RenderText.ALIGN_LEFT, true)
        local hasWindrow = getCropHasWindrow(memory, spec)
        local sc = v and v.spec_combine
        local isSwath = sc and (sc.isSwathActive == true)
        local chopHp = (d.chopperPowerHp and d.chopperPowerHp > 0 and d.chopperPowerHp) or (lc and lc.lastPowerChopper) or 0
        if hasWindrow and v and v.setIsSwathActive then
            local btnLbl = isSwath and tr("rhm_oem_windrow", "WINDROW (0 HP)")
                or string.format("%s (+%.0f HP)", tr("rhm_oem_chopper", "CHOPPER"), chopHp)
            drawOemButton(gui, 198, 507, 184, 30, btnLbl, function()
                if gui.activeVehicle and gui.activeVehicle.setIsSwathActive then
                    gui.activeVehicle:setIsSwathActive(not (gui.activeVehicle.spec_combine and gui.activeVehicle.spec_combine.isSwathActive), false)
                end
            end, C_FILL.btnBg, C_FILL.btnBrd, isSwath and C_TXT.text or C_TXT.limeBright, 10.0, fScale,
                isSwath and C_FILL.btnHover or C_FILL.limeDarkHover, isSwath and C_FILL.btnHoverBrd or C_FILL.limeDarkBrd, C_TXT.white)
        else
            -- Non-windrow crop (e.g., buckwheat, corn, canola): flat read-only readout, NOT a button
            local bx, by, bw, bh = oemRect(gui, 198, 507, 184, 30)
            drawCard(gui, bx, by, bw, bh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 5, 1)
            local badgeLbl = string.format("%s (+%.0f HP)", tr("rhm_oem_chopper", "CHOPPER"), chopHp)
            drawTextAt(bx + bw * 0.5, by + (bh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, badgeLbl, C_TXT.dim, RenderText.ALIGN_CENTER, true)
        end
    else
        drawTextAt(scx + (32 / 355) * scw, scy + (sch - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, getProcessLabel(machineType), C_TXT.dim, RenderText.ALIGN_LEFT, true)
        local _, mVal, _, _, _, _, mLbl, mTxtCol, _, mBadgeBg = getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)
        local bx, by, bw, bh = oemRect(gui, 198, 507, 184, 30)
        drawCard(gui, bx, by, bw, bh, mBadgeBg, nil, 5)
        local badgeTxt = (hasT3 and mVal > 0.1) and string.format("%s · %.1f%%", mLbl, mVal) or mLbl
        drawTextAt(bx + bw * 0.5, by + (bh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, badgeTxt, mTxtCol, RenderText.ALIGN_CENTER, true)
    end

    -- Right Top Card: Engine Load + Limit/Vanilla + Borderless Load Bar + 3 Sub-metrics (407, 68, 379, 164)
    local rx1, ry1, rw1, rh1 = oemRect(gui, 407, 68, 379, 164)
    drawCard(gui, rx1, ry1, rw1, rh1, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local loadVal = (d.load) or (lc and lc.getEngineLoad and lc:getEngineLoad()) or 0
    local loadTxtCol = (loadVal >= 98) and C_TXT.red or ((loadVal >= 90) and C_TXT.amber or C_TXT.limeBright)
    local loadFillCol = (loadVal >= 98) and C_FILL.red or ((loadVal >= 90) and C_FILL.amber or C_FILL.lime)
    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.80, 10.0 * fScale, string.upper(tr("rhm_ui_card_engine_load", "ENGINE LOAD")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.48, 36.0 * fScale, string.format("%.0f%%", loadVal), loadTxtCol, RenderText.ALIGN_LEFT, true)

    local recSpd = (d.recommendedSpeed and d.recommendedSpeed > 0 and d.recommendedSpeed) or (lc and lc.speedLimit) or 0
    local vanSpd = (lc and ((lc.vanillaWorkingSpeed and lc.vanillaWorkingSpeed > 0 and lc.vanillaWorkingSpeed) or (lc.genuineSpeedLimit and lc.genuineSpeedLimit > 0 and lc.genuineSpeedLimit))) or 0
    if vanSpd <= 0 and lc and lc.getAttachedHeaderInfo and v then
        local _, hSpd = lc:getAttachedHeaderInfo(v)
        vanSpd = hSpd or 0
    end
    if vanSpd <= 0 then vanSpd = 10.0 end
    drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.80, 10.0 * fScale, tr("rhm_oem_speed_limit", "Speed / Max"), C_TXT.dim, RenderText.ALIGN_RIGHT, false)
    local spdStr = (recSpd > 0 and recSpd < 100) and string.format("%.1f / %.0f", recSpd, vanSpd) or string.format("%.0f / %.0f", vanSpd, vanSpd)
    drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.54, 19.0 * fScale, spdStr, C_TXT.white, RenderText.ALIGN_RIGHT, true)

    local lbx, lby, lbw, lbh = oemRect(gui, 424, 158, 345, 10)
    drawCapsuleBar(gui, lbx, lby, lbw, lbh, C_FILL.trackEmpty, true, true)
    local loadFillRatio = math.max(0, math.min(1, loadVal / 100))
    if loadFillRatio > 0.005 then
        drawCapsuleBar(gui, lbx, lby, lbw * loadFillRatio, lbh, loadFillCol, true, true)
    end

    local sdiv2x, sdiv2y, sdiv2w, sdiv2h = oemRect(gui, 424, 180, 345, 1)
    gui:drawRect(sdiv2x, sdiv2y, sdiv2w, sdiv2h, C_FILL.divider)

    local isLossNA, effVal, _, _, _, totalLoss, grade, gradeTxt = computeLossSummary(gui, spec, memory, harvestContext, machineType)
    local yieldStr = hasT3 and string.format("%.1f t/ha", d.yield or 0) or "-- [T3]"
    local flowStr = hasT3 and string.format("%.0f t/h", d.tonPerHour or 0) or "-- [T3]"
    if RHM_UnitConverter and hasT3 then
        local unitSys = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.unitSystem) or 1
        local yv, ys = RHM_UnitConverter.convertYield(d.yield or 0, unitSys, spec and spec.lastFruitType)
        local pv, ps = RHM_UnitConverter.convertProductivity(d.tonPerHour or 0, unitSys, spec and spec.lastFruitType, d.litersPerHour)
        yieldStr = string.format("%.1f %s", yv or 0, ys or "t/ha")
        flowStr = string.format("%.0f %s", pv or 0, ps or "t/h")
    end

    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.20, 9.5 * fScale, tr("rhm_hud_hdr_yield", "YIELD"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(rx1 + rw1 * 0.045, ry1 + rh1 * 0.07, 13.0 * fScale, yieldStr, hasT3 and C_TXT.limeBright or C_TXT.dim, RenderText.ALIGN_LEFT, true)

    drawTextAt(rx1 + rw1 * 0.37, ry1 + rh1 * 0.20, 9.5 * fScale, tr("rhm_hud_hdr_throughput", "FLOW"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(rx1 + rw1 * 0.37, ry1 + rh1 * 0.07, 13.0 * fScale, flowStr, hasT3 and C_TXT.white or C_TXT.dim, RenderText.ALIGN_LEFT, true)

    if isLossNA then
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.20, 9.5 * fScale, tr("rhm_oem_speed_eff", "SPEED EFF."), C_TXT.dim, RenderText.ALIGN_RIGHT, false)
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.07, 13.0 * fScale, string.format("%.1f%%", effVal), C_TXT.limeBright, RenderText.ALIGN_RIGHT, true)
    else
        local lossDisp = hasT2 and string.format("%.1f%% [%s]", totalLoss, grade) or "-- [T2]"
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.20, 9.5 * fScale, tr("rhm_hud_hdr_loss", "LOSS"), C_TXT.dim, RenderText.ALIGN_RIGHT, false)
        drawTextAt(rx1 + rw1 * 0.955, ry1 + rh1 * 0.07, 13.0 * fScale, lossDisp, hasT2 and gradeTxt or C_TXT.dim, RenderText.ALIGN_RIGHT, true)
    end

    -- Right Bottom Card: Controls (407, 242, 379, 310)
    local rx2, ry2, rw2, rh2 = oemRect(gui, 407, 242, 379, 310)
    drawCard(gui, rx2, ry2, rw2, rh2, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local curTarget = (memory and memory.currentSettings and memory.currentSettings.targetEngineLoad) or 90
    local tlHitX, tlHitY, tlHitW, tlHitH = oemRect(gui, 419, 272, 355, 34)
    if gui:checkHover(tlHitX, tlHitY, tlHitW, tlHitH) then
        gui.hoveredParameter = "targetEngineLoad"
    end
    drawTextAt(rx2 + rw2 * 0.045, ry2 + rh2 * 0.91, 10.5 * fScale, tr("rhm_target_load", "Target Engine Load"), C_TXT.text, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx2 + rw2 * 0.955, ry2 + rh2 * 0.91, 13.0 * fScale, string.format("%d%%", curTarget), C_TXT.limeBright, RenderText.ALIGN_RIGHT, true)

    drawStepGlyphBtn(gui, 422, 276, 30, 24, false, function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter("targetEngineLoad", -1, isFast)
    end, fScale)
    drawInteractiveSlider(gui, 462, 283, 268, "targetEngineLoad", curTarget, nil, 0, fScale)
    drawStepGlyphBtn(gui, 740, 276, 30, 24, true, function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter("targetEngineLoad", 1, isFast)
    end, fScale)

    -- Honest Tier 4 toggles w/ live active-state pills (TRIM / -X% / disabled when clogging OFF)
    local isT4 = (packageLevel >= 4)
    local trimOn = isT4 and memory and memory.playerAutoTrim == true
    local trimActive = trimOn and isAutoTrimAdjusting(memory, orderedParams, harvestContext)
    local clogLvl = (d.clogLevel) or (spec and spec.cloggingSystem and spec.cloggingSystem.clogLevel) or 0
    local clogState = (d.clogState) or (spec and spec.cloggingSystem and spec.cloggingSystem.clogState) or 0
    local rhmSettings = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local cloggingEnabled = (rhmSettings == nil) or ((rhmSettings.cloggingMode or 2) > 1)
    local slugOn = isT4 and cloggingEnabled and memory ~= nil and memory.antiSlugEnabled == true
    local antiActive, _, _, antiReliefPct = false, 0, 1, 0
    if slugOn and lc and lc.getAntiSlugRelief then
        antiActive, _, _, antiReliefPct = lc:getAntiSlugRelief(gui.activeVehicle)
    end

    drawToggleButton(gui, 422, 308, 170, 28, tr("rhm_ui_auto_trim_label", "Auto-Trim"), isT4, trimOn, function()
        if memory and memory.requestSetPlayerAutoTrim then
            memory:requestSetPlayerAutoTrim(not (memory.playerAutoTrim == true))
        end
    end, fScale,
        trimActive and "TRIM" or (trimOn and "OK" or nil),
        trimActive and C_FILL.amberBg or nil,
        trimActive and C_FILL.amberBrd or nil,
        trimActive and C_TXT.amber or nil)

    drawToggleButton(gui, 600, 308, 170, 28, tr("rhm_ui_anti_slug_label", "Anti-Slug"), isT4 and cloggingEnabled, slugOn, function()
        if memory and memory.requestSetAntiSlug then
            memory:requestSetAntiSlug(not (memory.antiSlugEnabled == true))
        end
    end, fScale,
        (not cloggingEnabled and isT4) and "OFF" or (antiActive and string.format("-%d%%", antiReliefPct) or nil),
        antiActive and C_FILL.amberBg or nil,
        antiActive and C_FILL.amberBrd or nil,
        antiActive and C_TXT.amber or nil)

    -- Tier 4 Harvest Strategy 3-way selector (y = 342, h = 24)
    if isT4 then
        local curStrat = (memory and memory.harvestStrategy) or 1
        local stratLbls = {
            tr("rhm_strategy_balanced", "Balanced"),
            tr("rhm_strategy_purity", "Quality"),
            tr("rhm_strategy_throughput", "Max Output"),
        }
        for sIdx = 1, 3 do
            local sx = 422 + (sIdx - 1) * 118
            local isSel = (curStrat == sIdx)
            local _, _, btnWNorm = oemRect(gui, sx, 342, 102, 24)
            local lbl = utf8FitText(stratLbls[sIdx], btnWNorm, 9.2 * fScale, true)
            drawOemButton(gui, sx, 342, 112, 24, lbl, function()
                if memory and memory.requestSetHarvestStrategy then
                    memory:requestSetHarvestStrategy(sIdx)
                end
            end,
                isSel and C_FILL.limeDarkBg or C_FILL.btnBg,
                isSel and C_FILL.limeDarkBrd or C_FILL.btnBrd,
                isSel and C_TXT.limeBright or C_TXT.dim,
                9.2, fScale,
                isSel and C_FILL.limeDarkHover or C_FILL.btnHover,
                isSel and C_FILL.limeDarkBrd or C_FILL.btnHoverBrd,
                C_TXT.white, 4)
        end
    else
        local sx, sy, sw, sh = oemRect(gui, 422, 342, 348, 24)
        drawCard(gui, sx, sy, sw, sh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 4, 1)
        drawTextAt(sx + sw * 0.5, sy + (sh - 9.0 * fScale * 0.72) * 0.5, 9.0 * fScale,
            tr("rhm_strategy_label", "Strategy") .. " · [T4]", C_TXT.muted, RenderText.ALIGN_CENTER, true)
    end

    -- Clogging section
    local cdivx, cdivy, cdivw, cdivh = oemRect(gui, 422, 374, 348, 1)
    gui:drawRect(cdivx, cdivy, cdivw, cdivh, C_FILL.divider)

    local clogTxtCol = (clogLvl >= 65) and C_TXT.red or ((clogLvl >= 35) and C_TXT.amber or C_TXT.limeBright)
    local clogFillCol = (clogLvl >= 65) and C_FILL.red or ((clogLvl >= 35) and C_FILL.amber or C_FILL.lime)
    local clogTitle = string.upper(tr("rhm_oem_clogging", "CLOGGING"))
    if antiActive and antiReliefPct > 0 then
        clogTitle = string.format("%s · ANTI-SLUG -%d%%", clogTitle, antiReliefPct)
    elseif clogLvl >= 35 and d.clogCause and RHM_CloggingSystem and RHM_CloggingSystem.getCauseText then
        local causeStr = RHM_CloggingSystem.getCauseText(d.clogCause)
        if causeStr and causeStr ~= "" then
            clogTitle = clogTitle .. " · " .. causeStr
        end
    end
    clogTitle = utf8FitText(clogTitle, rw2 * 0.78, 10.0 * fScale, true)
    drawTextAt(rx2 + rw2 * 0.045, ry2 + rh2 * 0.50, 10.0 * fScale, clogTitle, antiActive and C_TXT.amber or C_TXT.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx2 + rw2 * 0.955, ry2 + rh2 * 0.50, 11.5 * fScale, string.format("%.0f%%", clogLvl), clogTxtCol, RenderText.ALIGN_RIGHT, true)

    local cbx2, cby2, cbw2, cbh2 = oemRect(gui, 422, 410, 348, 10)
    drawCapsuleBar(gui, cbx2, cby2, cbw2, cbh2, C_FILL.trackEmpty, true, true)
    if clogLvl > 0.5 then
        drawCapsuleBar(gui, cbx2, cby2, cbw2 * math.min(1, clogLvl / 100), cbh2, clogFillCol, true, true)
    end

    local clogMode = (g_realisticHarvestManager and g_realisticHarvestManager.settings and g_realisticHarvestManager.settings.cloggingMode) or 2
    local canReverse = (clogLvl > 0.5) and (clogState < 3 or clogMode ~= 3)
    local isReversing = d.isClogReversing == true
    local revLbl = isReversing and tr("rhm_oem_reversing", "REVERSING...") or tr("rhm_oem_reverse_btn", "Reverse Clear (RShift+B)")
    if canReverse then
        local isWarn = (clogLvl >= 35)
        drawOemButton(gui, 422, 432, 348, 34, revLbl, function()
            if not gui.activeVehicle or not RHM_ClogActionEvent then return end
            local spd = (gui.activeVehicle.getLastSpeed and gui.activeVehicle:getLastSpeed()) or 0
            if spd >= 1.2 then return end
            local ev = RHM_ClogActionEvent.new(gui.activeVehicle, RHM_ClogActionEvent.ACTION_SET_REVERSING, not isReversing)
            if g_server then ev:run(nil) else g_client:getServerConnection():sendEvent(ev) end
        end, isWarn and C_FILL.amberBg or C_FILL.btnBg, isWarn and C_FILL.amberBrd or C_FILL.btnBrd, isWarn and C_TXT.amber or C_TXT.text, 10.5, fScale,
            isWarn and C_FILL.amberHover or C_FILL.btnHover, isWarn and C_FILL.amber or C_FILL.btnHoverBrd, C_TXT.white)
    else
        -- Flat disabled non-clickable box when feeder is clean or completely jammed
        local rvx, rvy, rvw, rvh = oemRect(gui, 422, 432, 348, 34)
        drawCard(gui, rvx, rvy, rvw, rvh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 5, 1)
        drawTextAt(rvx + rvw * 0.5, rvy + (rvh - 10.2 * fScale * 0.72) * 0.5, 10.2 * fScale, revLbl, C_TXT.muted, RenderText.ALIGN_CENTER, true)
    end

    -- Bottom Tank/Field + neutral dark RShift+J button (brightens olive on hover)
    local tdivx, tdivy, tdivw, tdivh = oemRect(gui, 422, 492, 348, 1)
    gui:drawRect(tdivx, tdivy, tdivw, tdivh, C_FILL.divider)

    local tankStr
    if machineType == "forage" then
        tankStr = tr("rhm_oem_trailer_direct", "Direct trailer discharge")
    else
        local fillIdx = (v and v.spec_combine and v.spec_combine.fillUnitIndex) or 1
        local cap = (v and v.getFillUnitCapacity and v:getFillUnitCapacity(fillIdx)) or 0
        local lvl = (v and v.getFillUnitFillLevel and v:getFillUnitFillLevel(fillIdx)) or 0
        if cap > 0 then
            local pct = math.floor((lvl / cap) * 100 + 0.5)
            local lbl = (machineType == "cotton") and tr("rhm_oem_bale", "Bale") or tr("rhm_oem_tank", "Tank")
            tankStr = string.format("%s %d%%", lbl, pct)
        else
            tankStr = tr("rhm_oem_tank_na", "No hopper")
        end
    end
    local areaHa = (trip and trip.harvestedAreaHa) or 0
    drawTextAt(rx2 + rw2 * 0.045, ry2 + rh2 * 0.09, 10.5 * fScale, string.format("%s · %.2f ha", tankStr, areaHa), C_TXT.text, RenderText.ALIGN_LEFT, true)

    drawOemButton(gui, 680, 506, 90, 30, "RShift+J", function()
        if g_realisticHarvestManager and g_realisticHarvestManager.showHarvestHistoryGUI then
            gui:close()
            g_realisticHarvestManager:showHarvestHistoryGUI(gui.activeVehicle)
        end
    end, C_FILL.btnBg, C_FILL.btnBrd, C_TXT.limeBright, 10.2, fScale, C_FILL.limeDarkHover, C_FILL.limeDarkBrd, C_TXT.white)
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 2: SETTINGS (НАЛАШТ.)
-- ──────────────────────────────────────────────────────────────────────────────
local function drawStepCard(gui, x, y, w, h, p, machineType, memory, harvestContext, advDir, fScale, isThree)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    if gui:checkHover(rx, ry, rw, rh) then
        gui.hoveredParameter = p
    end
    drawCard(gui, rx, ry, rw, rh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local val = (memory and memory.currentSettings and memory.currentSettings[p]) or 50
    local pKey = RHM_CombineSettingsDatabase:getParamLabel(machineType, p)
    local pLbl = tr(pKey, p)
    local physStr = formatParamPhys(machineType, p, val)
    local baseVal = getFactoryBaseValue(memory, p, harvestContext)

    local titleMaxW = rw * (advDir ~= 0 and 0.72 or 0.80)
    drawTextAt(rx + rw * 0.06, ry + rh - 20 * fScale, 10.6 * fScale, utf8FitText(pLbl, titleMaxW, 10.6 * fScale, true), C_TXT.white, RenderText.ALIGN_LEFT, true)
    if isThree then
        drawTextAt(rx + rw * 0.06, ry + rh - 36 * fScale, 9.2 * fScale, utf8FitText(getParamShortSub(machineType, p), rw * 0.88, 9.2 * fScale, false), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    end

    -- Top-right sleek rounded Advisor pill (Tier 3+) or neutral dot
    if advDir ~= 0 then
        local ax, ay, aw, ah = oemRect(gui, x + w - 30, y + 9, 20, 18)
        local isUp = (advDir > 0)
        drawCard(gui, ax, ay, aw, ah, isUp and C_FILL.cyanBadgeBg or C_FILL.amberBg, isUp and C_FILL.cyan or C_FILL.amberBrd, 4, 1)
        drawTextAt(ax + aw * 0.5, ay + (ah - 11.5 * fScale * 0.72) * 0.5, 11.5 * fScale, isUp and "+" or "-", isUp and C_TXT.cyan or C_TXT.amber, RenderText.ALIGN_CENTER, true)
    else
        local dx, dy, dw, dh = oemRect(gui, x + w - 20, y + 12, 10, 10)
        drawCard(gui, dx, dy, dw, dh, C_FILL.dotOff, nil, 5)
    end

    local iconSz = isThree and 56 or 46
    local icCenterY = isThree and (ry + rh * 0.58) or (ry + rh * 0.60)
    drawIconCentered(gui, getMechIconName(machineType, p), rx + rw * 0.5, icCenterY, iconSz, C_FILL.iconLight, fScale)
    if isThree and baseVal ~= nil then
        local bStr = tr("rhm_oem_base_tick", "Base") .. ": " .. formatParamPhys(machineType, p, baseVal)
        drawTextAt(rx + rw * 0.5, ry + rh * 0.36, 9.6 * fScale, bStr, C_TXT.dim, RenderText.ALIGN_CENTER, false)
    end

    local btnY = y + h - 72
    drawStepGlyphBtn(gui, x + 10, btnY, 30, 26, false, function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter(p, -1, isFast)
    end, fScale)

    local vx, vy, vw, vh = oemRect(gui, x + 44, btnY, w - 88, 26)
    drawCard(gui, vx, vy, vw, vh, C_FILL.silverBg, C_FILL.silverBrd, 4, 1)
    drawTextAt(vx + vw * 0.5, vy + (vh - 11.8 * fScale * 0.72) * 0.5, 11.8 * fScale, physStr, C_TXT.darkTxt, RenderText.ALIGN_CENTER, true)

    drawStepGlyphBtn(gui, x + w - 40, btnY, 30, 26, true, function()
        local isFast = Input.isKeyPressed(Input.KEY_lshift) or Input.isKeyPressed(Input.KEY_rshift)
        gui:stepParameter(p, 1, isFast)
    end, fScale)

    drawInteractiveSlider(gui, x + 14, y + h - 28, w - 28, p, val, baseVal, advDir, fScale)
end

-- Rounded mini instrument row inside Left Monitor Card (ZERO sharp squares!)
local function drawInstrumentBarRow(gui, x, y, w, h, label, valueText, ratio, fillCol, valTxtCol, fScale)
    local rx, ry, rw, rh = oemRect(gui, x, y, w, h)
    drawCard(gui, rx, ry, rw, rh, C_FILL.trackBg, C_FILL.cardBrd, 5, 1)
    drawTextAt(rx + rw * 0.05, ry + rh * 0.50, 9.8 * fScale, label, C_TXT.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(rx + rw * 0.95, ry + rh * 0.50, 10.2 * fScale, valueText, valTxtCol, RenderText.ALIGN_RIGHT, true)
    local bx, by, bw, bh = oemRect(gui, x + 10, y + h - 9, w - 20, 5)
    drawCapsuleBar(gui, bx, by, bw, bh, C_FILL.trackEmpty, true, true)
    local r = math.max(0.0, math.min(1.0, ratio or 0.0))
    if r > 0.01 then
        drawCapsuleBar(gui, bx, by, math.max(bh * 0.9, bw * r), bh, fillCol, true, true)
    end
end

local function drawSettingsTab(gui, spec, memory, orderedParams, machineType, packageLevel, cachedCropSettings, harvestContext, isStrictTier, fScale)
    local hasT2 = (not isStrictTier) or (packageLevel >= 2)
    local hasT3 = (not isStrictTier) or (packageLevel >= 3)
    local isT4 = (packageLevel >= 4)
    local adv = (hasT3 and memory and memory.computeAdvisorHints) and memory:computeAdvisorHints(memory.currentCrop, harvestContext) or nil

    local _, mVal, _, _, _, _, mLbl, mTxtCol, mFillCol = getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)
    local _, tempC = getClockAndTempStr()
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local dewPct = math.floor(((spec and spec.data and spec.data.strawWetnessRatio) or (mSys and mSys.strawWetness) or 0) * 100 + 0.5)

    -- Top 3 Condition Pills (y = 68, h = 38)
    local p1x, p1y, p1w, p1h = oemRect(gui, 16, 68, 250, 38)
    drawCard(gui, p1x, p1y, p1w, p1h, C_FILL.cardBg, C_FILL.cardBrd, 5, 1)
    local presetStr = (memory and memory.currentProfile and memory.currentProfile ~= "") and memory.currentProfile
        or ((memory and memory.hasManualTuning) and tr("rhm_oem_preset_custom", "Manual") or tr("rhm_oem_preset_factory", "Factory"))
    drawTextAt(p1x + p1w * 0.05, p1y + (p1h - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, utf8FitText(presetStr, p1w * 0.62, 10.5 * fScale, true), C_TXT.white, RenderText.ALIGN_LEFT, true)
    do
        local cx1, cy1, cw1, ch1 = oemRect(gui, 188, 76, 70, 22)
        local hov = gui:checkHover(cx1, cy1, cw1, ch1)
        if hov then
            drawCard(gui, cx1, cy1, cw1, ch1, C_FILL.hoverPillBg, nil, 4)
        end
        drawTextAt(cx1 + cw1 * 0.5, cy1 + (ch1 - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, tr("rhm_oem_change", "Change"), hov and C_TXT.white or C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
        registerBtn(gui, cx1, cy1, cw1, ch1, function() gui.oemTab = 4 end)
    end

    local p2x, p2y, p2w, p2h = oemRect(gui, 276, 68, 250, 38)
    drawCard(gui, p2x, p2y, p2w, p2h, C_FILL.cardBg, C_FILL.cardBrd, 5, 1)
    local c2Txt = (mVal > 0.1) and string.format("%s · %.1f%%", mLbl, mVal) or mLbl
    drawIconCentered(gui, "moisture", p2x + (20 / 250) * p2w, p2y + p2h * 0.5, 18, mFillCol, fScale)
    drawTextAt(p2x + (36 / 250) * p2w, p2y + (p2h - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, utf8FitText(c2Txt, p2w * 0.80, 10.5 * fScale, true), mTxtCol, RenderText.ALIGN_LEFT, true)

    local p3x, p3y, p3w, p3h = oemRect(gui, 536, 68, 250, 38)
    drawCard(gui, p3x, p3y, p3w, p3h, C_FILL.cardBg, C_FILL.cardBrd, 5, 1)
    local sign = (tempC > 0) and "+" or ""
    local c3Txt = string.format("%s %d%% · %s%.0f°C", tr("rhm_oem_dew", "Dew"), dewPct, sign, tempC)
    drawIconCentered(gui, "tab_moisture", p3x + (20 / 250) * p3w, p3y + p3h * 0.5, 18, C_FILL.lime, fScale)
    drawTextAt(p3x + (36 / 250) * p3w, p3y + (p3h - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, c3Txt, C_TXT.white, RenderText.ALIGN_LEFT, true)

    -- Left Instrument Monitor Card (16, 116, 246, 436) — rounded cards & capsule bars only
    local mx, my, mw, mh = oemRect(gui, 16, 116, 246, 436)
    drawCard(gui, mx, my, mw, mh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local dSpec = (spec and spec.data) or {}
    local isLossNA, effVal, calibLoss, envLoss, wearLoss, totalLoss, _, gradeTxt, loadLoss, slopeLoss = computeLossSummary(gui, spec, memory, harvestContext, machineType)
    local monTitle = isLossNA and tr("rhm_oem_monitor_work", "Work Monitor") or tr("rhm_oem_monitor_loss", "Loss Monitor")
    drawTextAt(mx + mw * 0.5, my + mh * 0.935, 10.2 * fScale, string.upper(monTitle), C_TXT.dim, RenderText.ALIGN_CENTER, true)

    if isLossNA then
        drawTextAt(mx + mw * 0.5, my + mh * 0.835, 32.0 * fScale, string.format("%.0f%%", effVal), C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
        drawTextAt(mx + mw * 0.5, my + mh * 0.772, 9.6 * fScale, tr("rhm_oem_speed_eff", "Throughput Eff."), C_TXT.dim, RenderText.ALIGN_CENTER, false)
    elseif not hasT2 then
        drawTextAt(mx + mw * 0.5, my + mh * 0.835, 24.0 * fScale, "-- [T2]", C_TXT.dim, RenderText.ALIGN_CENTER, true)
        drawTextAt(mx + mw * 0.5, my + mh * 0.772, 9.4 * fScale, tr("rhm_oem_req_t2", "Requires Tier 2"), C_TXT.dim, RenderText.ALIGN_CENTER, false)
    else
        drawTextAt(mx + mw * 0.5, my + mh * 0.835, 32.0 * fScale, string.format("%.1f%%", totalLoss), gradeTxt, RenderText.ALIGN_CENTER, true)
        local brk
        local brkFont = 9.4 * fScale
        if (loadLoss or 0) >= 0.05 then
            if (wearLoss or 0) >= 0.05 then
                brkFont = 8.5 * fScale
                brk = string.format("%s %.1f · %s %.1f · %s %.1f · %s %.1f",
                    tr("rhm_oem_lbl_cal", "Cal"), calibLoss,
                    tr("rhm_oem_lbl_load", "Load"), loadLoss,
                    tr("rhm_oem_lbl_env", "Env"), envLoss,
                    tr("rhm_oem_lbl_wear", "Wear"), wearLoss)
            else
                brkFont = 9.2 * fScale
                brk = string.format("%s %.1f · %s %.1f · %s %.1f",
                    tr("rhm_oem_lbl_cal", "Cal"), calibLoss,
                    tr("rhm_oem_lbl_load", "Load"), loadLoss,
                    tr("rhm_oem_lbl_env", "Env"), envLoss)
            end
        else
            brk = string.format("%s %.1f · %s %.1f · %s %.1f",
                tr("rhm_oem_lbl_cal", "Cal"), calibLoss, tr("rhm_oem_lbl_env", "Env"), envLoss, tr("rhm_oem_lbl_wear", "Wear"), wearLoss)
        end
        drawTextAt(mx + mw * 0.5, my + mh * 0.772, brkFont, utf8FitText(brk, mw * 0.92, brkFont, false), C_TXT.dim, RenderText.ALIGN_CENTER, false)
    end

    -- 3 Rounded Capsule Monitor Bars (SEP / CLN / TAILINGS or EFF.)
    local sepVal = (not isLossNA) and ((memory and memory.sepLossPct) or dSpec.sepLossPct or 0.0) or 0.0
    local clnVal = (not isLossNA) and ((memory and memory.clnLossPct) or dSpec.clnLossPct or 0.0) or 0.0
    if not isLossNA then
        sepVal = sepVal + (loadLoss or 0) * 0.65 + (slopeLoss or 0) * 0.30
        clnVal = clnVal + (loadLoss or 0) * 0.35 + (slopeLoss or 0) * 0.70
    end
    local tailVal = (dSpec.tailingsRatio) or (memory and memory.tailingsRatio) or 0.0

    local function lossColor(v)
        if v >= 1.5 then return C_FILL.red, C_TXT.red
        elseif v >= 0.45 then return C_FILL.amber, C_TXT.amber
        end
        return C_FILL.lime, C_TXT.limeBright
    end
    local sepFill, sepTxt = lossColor(sepVal)
    local clnFill, clnTxt = lossColor(clnVal)
    local tailFill = (tailVal >= 58) and C_FILL.red or ((tailVal >= 28) and C_FILL.amber or C_FILL.lime)
    local tailTxt = (tailVal >= 58) and C_TXT.red or ((tailVal >= 28) and C_TXT.amber or C_TXT.limeBright)

    local sepLbl = tr("rhm_oem_sep_label", "Separation")
    local clnLbl = tr("rhm_oem_cln_label", "Cleaning")
    local tailLbl = tr("rhm_quality_tailings_short", "Tailings")
    local effLbl = tr("rhm_oem_speed_eff", "Throughput Eff.")

    if hasT2 then
        drawInstrumentBarRow(gui, 28, 230, 222, 32, sepLbl, string.format("%.2f%%", sepVal), sepVal / 3.0, sepFill, sepTxt, fScale)
        drawInstrumentBarRow(gui, 28, 268, 222, 32, clnLbl, string.format("%.2f%%", clnVal), clnVal / 3.0, clnFill, clnTxt, fScale)
        if machineType == "grain" then
            drawInstrumentBarRow(gui, 28, 306, 222, 32, tailLbl,
                string.format("%.0f%%", tailVal), tailVal / 100.0, tailFill, tailTxt, fScale)
        else
            drawInstrumentBarRow(gui, 28, 306, 222, 32, effLbl,
                string.format("%.0f%%", effVal), effVal / 100.0, C_FILL.lime, C_TXT.limeBright, fScale)
        end
    else
        drawInstrumentBarRow(gui, 28, 230, 222, 32, sepLbl, "-- [T2]", 0.0, C_FILL.dotOff, C_TXT.dim, fScale)
        drawInstrumentBarRow(gui, 28, 268, 222, 32, clnLbl, "-- [T2]", 0.0, C_FILL.dotOff, C_TXT.dim, fScale)
        if machineType == "grain" then
            drawInstrumentBarRow(gui, 28, 306, 222, 32, tailLbl, "-- [T2]", 0.0, C_FILL.dotOff, C_TXT.dim, fScale)
        else
            drawInstrumentBarRow(gui, 28, 306, 222, 32, effLbl, "-- [T2]", 0.0, C_FILL.dotOff, C_TXT.dim, fScale)
        end
    end

    -- Rounded Bunker Quality Card (y = 344, h = 62) — stays visible when idle on grain/supported crops
    local rhmSets = g_realisticHarvestManager and g_realisticHarvestManager.settings
    local qMode = (rhmSets and rhmSets.grainQualityMode) or 3
    local qSupported = (dSpec.hasQualitySupport == true) or (machineType == "grain")
        or (RHM_GrainQualityManager and RHM_GrainQualityManager.isCropQualitySupported and memory and memory.currentCrop and RHM_GrainQualityManager.isCropQualitySupported(memory.currentCrop))
    if qMode > 1 and qSupported then
        local qx, qy, qw, qh = oemRect(gui, 28, 344, 222, 62)
        if not hasT2 then
            drawCard(gui, qx, qy, qw, qh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 5, 1)
            drawTextAt(qx + qw * 0.5, qy + (qh - 9.6 * fScale * 0.72) * 0.5, 9.6 * fScale,
                string.upper(tr("rhm_quality_grade_title", "QUALITY")) .. " · -- [T2]", C_TXT.dim, RenderText.ALIGN_CENTER, true)
        else
            drawCard(gui, qx, qy, qw, qh, C_FILL.cardInner, C_FILL.cardBrd, 5, 1)
            local hasBunker = (rhm_Combine and rhm_Combine.hasBunkerCrop and gui.activeVehicle and rhm_Combine.hasBunkerCrop(gui.activeVehicle)) == true
            local useBunker = hasBunker and ((dSpec.grainGrade or 0) >= 1)
            local impVal = useBunker and (dSpec.impurityPct or 0.0) or ((memory and memory.instantImpurityPct) or dSpec.impurityPct or 0.0)
            local crkVal = useBunker and (dSpec.crackedPct or 0.0) or ((memory and memory.instantCrackedPct) or dSpec.crackedPct or 0.0)
            local rawGrade = useBunker and dSpec.grainGrade or ((memory and memory.instantGrainGrade) or dSpec.grainGrade)
            local gIdx = math.max(1, math.min(4, math.floor((rawGrade and rawGrade >= 1) and rawGrade or 2)))

            local isRootQ = (machineType == "root" or dSpec.moistureMode == "soil")
            local hasExtMoist = (RHM_MoistureAdapter and RHM_MoistureAdapter.hasExternalPricingProvider
                and RHM_MoistureAdapter.hasExternalPricingProvider()) or false
            local isMoistOn = not (rhmSets and rhmSets.enableMoisture == false)
            local ignoreMoist = isRootQ or hasExtMoist or (not isMoistOn)
            local isMoistCapped = false
            if (not ignoreMoist) and RHM_CombineMemory and RHM_CombineMemory.computeCropQualityGrade then
                local dryGrade = RHM_CombineMemory.computeCropQualityGrade(impVal, crkVal, 0.0, (dSpec.moistureLimit or 14.5), true)
                if gIdx > dryGrade then
                    isMoistCapped = true
                end
            end

            local gCol = (gIdx == 1) and C_TXT.limeBright or ((gIdx == 3) and C_TXT.amber or ((gIdx == 4) and C_TXT.red or C_TXT.white))
            local classStr = tr("rhm_quality_class_" .. tostring(gIdx), "Class " .. tostring(gIdx))
            local rightBadge = classStr
            if qMode == 3 then
                if gIdx == 1 then
                    rightBadge = string.format("%s (+5%% $)", classStr)
                elseif gIdx == 3 then
                    rightBadge = string.format("%s (-8%% $)", classStr)
                elseif gIdx == 4 then
                    rightBadge = string.format("%s (-16%% $)", classStr)
                end
            end
            drawTextAt(qx + qw * 0.05, qy + qh * 0.65, 9.2 * fScale, string.upper(tr("rhm_quality_grade_title", "QUALITY")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
            drawTextAt(qx + qw * 0.95, qy + qh * 0.65, 9.8 * fScale, rightBadge, gCol, RenderText.ALIGN_RIGHT, true)

            local impLbl, crkLbl
            if RHM_GrainQualityManager and RHM_GrainQualityManager.getQualityLabels then
                impLbl, crkLbl = RHM_GrainQualityManager.getQualityLabels(machineType)
            else
                impLbl = tr("rhm_quality_impurity_short", "Trash")
                crkLbl = tr("rhm_quality_cracked_short", "Cracked")
            end
            local line2 = string.format("%s %.1f%% · %s %.1f%%", impLbl, impVal, crkLbl, crkVal)
            if isMoistCapped then
                line2 = string.format("%s · %s", line2, tr("rhm_oem_wet_cap", "Wet!"))
            end
            local line2Col = isMoistCapped and C_TXT.amber or C_TXT.text
            drawTextAt(qx + qw * 0.5, qy + qh * 0.24, 9.6 * fScale, utf8FitText(line2, qw * 0.92, 9.6 * fScale, false), line2Col, RenderText.ALIGN_CENTER, false)
        end
    end

    -- Advisor / Sensor Hint Pill (y = 414, h = 42)
    local hpx, hpy, hpw, hph = oemRect(gui, 28, 414, 222, 42)
    if hasT3 and adv then
        local hasHint = (adv.topCount or 0) > 0
        drawCard(gui, hpx, hpy, hpw, hph, hasHint and C_FILL.cyanBadgeBg or C_FILL.limeDarkBg, hasHint and C_FILL.cyan or C_FILL.limeDarkBrd, 5, 1)
        local advMsg = tr(adv.msgKey or "rhm_adv_optimal", adv.msgFallback or "Balanced")
        drawTextAt(hpx + hpw * 0.5, hpy + (hph - 9.8 * fScale * 0.72) * 0.5, 9.8 * fScale,
            utf8FitText(advMsg, hpw * 0.92, 9.8 * fScale, true), hasHint and C_TXT.cyan or C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
    else
        drawCard(gui, hpx, hpy, hpw, hph, C_FILL.btnDisabledBg, C_FILL.cardBrd, 5, 1)
        local hintStr = hasT2 and tr("rhm_oem_advisor_t3", "Live Advisor [T3]") or tr("rhm_oem_manual", "MANUAL · Factory Base")
        drawTextAt(hpx + hpw * 0.5, hpy + (hph - 9.6 * fScale * 0.72) * 0.5, 9.6 * fScale, utf8FitText(hintStr, hpw * 0.92, 9.6 * fScale, true), C_TXT.dim, RenderText.ALIGN_CENTER, true)
    end

    -- Live clickable Auto-Trim pill on Tier 4 (y = 462, h = 30)
    if isT4 then
        local trimOn = (memory and memory.playerAutoTrim == true)
        local trimActive = trimOn and isAutoTrimAdjusting(memory, orderedParams, harvestContext)
        local atLabel = trimOn and (trimActive and "AUTO-TRIM · TRIM" or "AUTO-TRIM · OK") or "AUTO-TRIM · OFF"
        local atBg = trimOn and (trimActive and C_FILL.amberBg or C_FILL.limeDarkBg) or C_FILL.btnBg
        local atBrd = trimOn and (trimActive and C_FILL.amberBrd or C_FILL.limeDarkBrd) or C_FILL.btnBrd
        local atTxt = trimOn and (trimActive and C_TXT.amber or C_TXT.limeBright) or C_TXT.dim
        drawOemButton(gui, 28, 462, 222, 30, atLabel, function()
            if memory and memory.requestSetPlayerAutoTrim then
                memory:requestSetPlayerAutoTrim(not (memory.playerAutoTrim == true))
            end
        end, atBg, atBrd, atTxt, 10.0, fScale, C_FILL.btnHover, C_FILL.lime, C_TXT.white, 5)
    end

    -- Unstretched procedural Factory Reset & Auto AI buttons (radius=6, crisp hover)
    drawOemButton(gui, 28, 502, 107, 36, tr("rhm_ui_btn_factory", "Factory"), function()
        if memory and memory.requestResetSettings then memory:requestResetSettings() end
    end, C_FILL.btnBg, C_FILL.btnBrd, C_TXT.white, 10.8, fScale, C_FILL.btnHover, C_FILL.btnHoverBrd, C_TXT.white, 6)

    if isT4 then
        drawOemButton(gui, 143, 502, 107, 36, tr("rhm_ui_btn_ai_auto", "Auto-Tune"), function()
            if memory and memory.requestAutoSettings then memory:requestAutoSettings() end
        end, C_FILL.lime, C_FILL.lime, C_TXT.darkTxt, 10.8, fScale, C_FILL.limeHover, C_FILL.limeHover, C_TXT.darkTxt, 6)
    else
        local bx, by, bw, bh = oemRect(gui, 143, 502, 107, 36)
        drawCard(gui, bx, by, bw, bh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 6, 1)
        drawTextAt(bx + bw * 0.5, by + (bh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, tr("rhm_ui_btn_auto_locked", "AI [T4]"), C_TXT.muted, RenderText.ALIGN_CENTER, true)
    end

    -- Right Parameter Cards Grid (274, 116, 512, 436)
    local nParams = #orderedParams
    if nParams <= 3 then
        for i, p in ipairs(orderedParams) do
            local advDir = (adv and adv.dirs and adv.dirs[p]) or 0
            drawStepCard(gui, 274 + (i - 1) * 174, 116, 164, 436, p, machineType, memory, harvestContext, advDir, fScale, true)
        end
    else
        for i = 1, 2 do
            if orderedParams[i] then
                local p = orderedParams[i]
                local advDir = (adv and adv.dirs and adv.dirs[p]) or 0
                drawStepCard(gui, 274 + (i - 1) * 261, 116, 251, 213, p, machineType, memory, harvestContext, advDir, fScale, false)
            end
        end
        for i = 3, math.min(5, nParams) do
            local p = orderedParams[i]
            local advDir = (adv and adv.dirs and adv.dirs[p]) or 0
            drawStepCard(gui, 274 + (i - 3) * 174, 339, 164, 213, p, machineType, memory, harvestContext, advDir, fScale, false)
        end
    end
end

-- Reads real FS25 damage percentages and live motorized fuel consumption
local function getMachineWearAndFuel(vehicle)
    local combineWearPct = 0
    local cutterWearPct = 0
    local fuelLh = 0
    if not vehicle then
        return combineWearPct, cutterWearPct, fuelLh
    end
    if vehicle.getDamageAmount then
        combineWearPct = (vehicle:getDamageAmount() or 0) * 100
    end
    if vehicle.spec_cutter and vehicle.getDamageAmount then
        cutterWearPct = math.max(cutterWearPct, (vehicle:getDamageAmount() or 0) * 100)
    end
    if vehicle.getAttachedImplements then
        local impls = vehicle:getAttachedImplements()
        if impls then
            for _, impl in ipairs(impls) do
                local obj = impl and impl.object
                if obj and obj.spec_cutter and obj.getDamageAmount then
                    cutterWearPct = math.max(cutterWearPct, (obj:getDamageAmount() or 0) * 100)
                end
            end
        end
    end
    local carrier = (vehicle.getRootVehicle and vehicle:getRootVehicle()) or vehicle.rootVehicle or vehicle
    if carrier and carrier.spec_motorized and carrier.spec_motorized.lastFuelUsage and carrier.spec_motorized.lastFuelUsage > 0 then
        fuelLh = carrier.spec_motorized.lastFuelUsage
    elseif vehicle.spec_rhm_Combine and vehicle.spec_rhm_Combine.data and (vehicle.spec_rhm_Combine.data.fuelUsageLh or 0) > 0 then
        fuelLh = vehicle.spec_rhm_Combine.data.fuelUsageLh
    end
    return combineWearPct, cutterWearPct, fuelLh
end

-- Computes physical max valid fuel burn rate (L/h) from vehicle consumer specs to reject
-- engine 1-liter flush frame spikes (100,000+ L/h) in Motorized:updateConsumers.
local function getMaxValidFuelLh(carrier)
    local bestUsage = 0
    local consumers = carrier and carrier.spec_motorized and carrier.spec_motorized.consumers
    if consumers then
        for _, c in pairs(consumers) do
            if c and c.permanentConsumption and (c.usage or 0) > bestUsage then
                local ft = c.fillType
                if ft == FillType.DIESEL or ft == FillType.ELECTRICCHARGE or ft == FillType.METHANE then
                    bestUsage = c.usage
                end
            end
        end
    end
    local ratedLh = bestUsage * 3600000.0
    return math.max(450.0, ratedLh * 4.5)
end

-- Realistic ECU-style fuel readout: spike-filtered EMA rolling average + 500 ms stepped digital update (zero allocations)
local function getSmoothedFuelLh(gui, vehicle, rawFuelLh)
    local raw = math.max(0, rawFuelLh or 0)
    local now = g_time or 0
    local carrier = (vehicle and ((vehicle.getRootVehicle and vehicle:getRootVehicle()) or vehicle.rootVehicle)) or vehicle
    local maxValidLh = getMaxValidFuelLh(carrier)

    -- Reject single-frame 1-liter flush spike from Motorized:updateConsumers
    if raw > maxValidLh then
        if gui._oemFuelVeh == vehicle and gui._oemFuelSmooth ~= nil then
            gui._oemFuelLastTime = now
            return gui._oemFuelDisp or gui._oemFuelSmooth
        end
        return 0
    end

    -- Reject single-frame 0 L/h dip when AI worker has helperBuyFuel enabled on the flush frame
    local isMotorRunning = (carrier ~= nil and carrier.getIsMotorStarted ~= nil and carrier:getIsMotorStarted() == true)
        or (carrier ~= nil and carrier.spec_motorized ~= nil and MotorState ~= nil and carrier.spec_motorized.motorState == MotorState.ON)
    if raw < 0.001
        and isMotorRunning
        and gui._oemFuelVeh == vehicle and (gui._oemFuelSmooth or 0) > 1.0 then
        gui._oemFuelLastTime = now
        return gui._oemFuelDisp or gui._oemFuelSmooth
    end

    if gui._oemFuelVeh ~= vehicle
        or gui._oemFuelLastTime == nil
        or (now - gui._oemFuelLastTime) > 5000
        or now < gui._oemFuelLastTime then
        gui._oemFuelVeh = vehicle
        gui._oemFuelSmooth = raw
        gui._oemFuelDisp = raw
        gui._oemFuelLastTime = now
        gui._oemFuelDispTime = now
        return raw
    end

    local dtSec = math.max(0, math.min(1.0, (now - gui._oemFuelLastTime) / 1000.0))
    gui._oemFuelLastTime = now

    local prev = gui._oemFuelSmooth or raw
    local tau = (raw < 0.05) and 0.35 or 2.5
    local alpha = 1.0 - math.exp(-dtSec / tau)
    local smooth = prev + (raw - prev) * alpha
    if raw < 0.05 and smooth < 0.15 then
        smooth = 0.0
    end
    gui._oemFuelSmooth = smooth

    local disp = gui._oemFuelDisp
    local dispAge = now - (gui._oemFuelDispTime or now)
    if disp == nil or dispAge >= 500
        or (smooth == 0.0 and disp > 0.0)
        or (disp == 0.0 and smooth >= 0.5) then
        gui._oemFuelDisp = smooth
        gui._oemFuelDispTime = now
        return smooth
    end
    return disp
end

local function drawMiniBar(gui, x, y, w, h, ratio, fillCol)
    local bx, by, bw, bh = oemRect(gui, x, y, w, h)
    drawCapsuleBar(gui, bx, by, bw, bh, C_FILL.trackBg, true, true)
    local r = math.max(0, math.min(1, ratio or 0))
    if r > 0.005 then
        drawCapsuleBar(gui, bx, by, bw * r, bh, fillCol, true, true)
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 3: SYSTEMS (СИСТЕМИ) — Machine-authentic sub-tiles, wear & live fuel
-- ──────────────────────────────────────────────────────────────────────────────
local function drawSystemsTab(gui, spec, memory, machineType, packageLevel, isStrictTier, fScale)
    if isStrictTier and packageLevel < 3 then
        drawLockScreen(gui, tr("rhm_oem_lock_t3_title", "Telemetry Package Required (Tier 3)"),
            tr("rhm_oem_lock_t3_desc", "Upgrade this combine in the workshop to unlock 3-layer moisture, 18h forecast & power balance."), fScale)
        return
    end

    local d = (spec and spec.data) or {}
    local mSys = g_realisticHarvestManager and g_realisticHarvestManager.moistureSystem
    local isRoot = (machineType == "root")
    local _, mVal, mLimit, mMinDry, mMode, _, mLbl, mTxtCol, mFillCol, mBadgeBg = getMoistureDisplay(spec, machineType, isStrictTier, packageLevel)

    -- ── Top Card: Moisture & Weather (16, 68, 770, 238) ──
    local mx, my, mw, mh = oemRect(gui, 16, 68, 770, 238)
    drawCard(gui, mx, my, mw, mh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local hx, hy, _, hh = oemRect(gui, 34, 78, 500, 24)
    local iconUnit = fScale * ((g_screenHeight or 1080) / (g_screenWidth or 1920))
    drawIconCentered(gui, "tab_moisture", hx + 10 * iconUnit, hy + hh * 0.5, 20, C_FILL.lime, fScale)
    drawTextAt(hx + 28 * iconUnit, hy + (hh - 11.2 * fScale * 0.72) * 0.5, 11.2 * fScale, string.upper(tr("rhm_oem_moisture_3layer", "MOISTURE & WEATHER")), C_TXT.white, RenderText.ALIGN_LEFT, true)

    -- Soft borderless status info badge
    local sbx, sby, sbw, sbh = oemRect(gui, 634, 78, 134, 24)
    drawCard(gui, sbx, sby, sbw, sbh, mBadgeBg, nil, 5)
    drawTextAt(sbx + sbw * 0.5, sby + (sbh - 9.6 * fScale * 0.72) * 0.5, 9.6 * fScale, mLbl, mTxtCol, RenderText.ALIGN_CENTER, true)

    -- Two-sided Moisture Window Bar w/ sweetBand shading
    local minS = (mMode == "soil") and 10 or math.max(2, mMinDry - 4)
    local maxS = (mMode == "soil") and 38 or math.min(85, mLimit + 8)
    local span = math.max(1, maxS - minS)
    local wlx, wly, wlw, wlh = oemRect(gui, 34, 112, 734, 16)
    drawTextAt(wlx, wly + (wlh - 9.8 * fScale * 0.72) * 0.5, 9.8 * fScale, tr("rhm_oem_window", "Moisture Scale"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    local optShort = tr("rhm_oem_opt_short", "Opt.")
    local curStr = (mVal > 0.1) and string.format("%.1f%%", mVal) or "--"
    local winRngStr = (mMinDry > 0.01)
        and string.format("%s · %s %.1f–%.1f%%", curStr, optShort, mMinDry, mLimit)
        or string.format("%s · %s <= %.1f%%", curStr, optShort, mLimit)
    drawTextAt(wlx + wlw, wly + (wlh - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, winRngStr, C_TXT.white, RenderText.ALIGN_RIGHT, true)

    local bx, by, bw, bh = oemRect(gui, 34, 134, 734, 12)
    drawCapsuleBar(gui, bx, by, bw, bh, C_FILL.trackEmpty, true, true)
    local tMax = math.max(0, math.min(1, (mLimit - minS) / span))
    local tMin = (mMinDry > 0) and math.max(0, math.min(1, (mMinDry - minS) / span)) or 0
    if tMax > tMin then
        drawCapsuleBar(gui, bx + tMin * bw, by, (tMax - tMin) * bw, bh, C_FILL.sweetBand, tMin <= 0.01, tMax >= 0.99)
    end
    if mVal > 0.1 then
        local fillR = math.max(0, math.min(1, (mVal - minS) / span))
        if fillR > 0.005 then
            drawCapsuleBar(gui, bx, by, bw * fillR, bh, mFillCol, true, true)
        end
    end
    if mMinDry > 0 then
        drawTickMarker(gui, bx + tMin * bw, by, bh, C_FILL.orange, 3)
    end
    drawTickMarker(gui, bx + tMax * bw, by, bh, C_FILL.white, 3)

    -- 4 Machine-Authentic Recessed Metric Sub-Tiles (176x88, gap 10)
    local dewPct = math.floor(((d.strawWetnessRatio) or (mSys and mSys.strawWetness) or 0) * 100 + 0.5)
    local soilPct = (d.soilMoisturePct) or (mSys and (12.0 + (mSys.soilWetness or 0.25) * 26.0)) or 18.0
    local _, tempC = getClockAndTempStr()
    local dryIdx = (d.drynessIndex) or (mSys and mSys.drynessIndex) or 0
    local frostIdx = (d.soilFrost) or (mSys and mSys.soilFrost) or 0
    local tempRatio = (tempC + 5) / 43.0
    local tempCol = (tempC <= 2) and C_FILL.ice or ((tempC >= 28) and C_FILL.orange or C_FILL.lime)

    local tiles
    if isRoot then
        tiles = {
            { lbl = tr("rhm_oem_soil", "Soil"),   val = string.format("%.1f%%", soilPct),
              txtCol = (frostIdx >= 0.28) and C_TXT.ice or C_TXT.cyan, barR = (soilPct - 10) / 28,
              barCol = (frostIdx >= 0.28) and C_FILL.ice or C_FILL.cyan, icon = "moisture" },
            { lbl = tr("rhm_oem_frost", "Frost"), val = string.format("%d%%", math.floor(math.max(0, math.min(1, frostIdx)) * 100 + 0.5)),
              txtCol = (frostIdx >= 0.28) and C_TXT.ice or C_TXT.text, barR = frostIdx, barCol = C_FILL.ice, icon = nil },
            { lbl = tr("rhm_oem_dew", "Dew"),     val = string.format("%d%%", dewPct),    txtCol = C_TXT.white, barR = dewPct / 100, barCol = C_FILL.cyan, icon = "tab_moisture" },
            { lbl = tr("rhm_oem_air", "Air"),     val = string.format("%s%.0f°C", tempC > 0 and "+" or "", tempC), txtCol = C_TXT.white, barR = tempRatio, barCol = tempCol, icon = nil },
        }
    else
        local moistMax = math.max(25, mLimit * 1.5)
        tiles = {
            { lbl = tr("rhm_hud_hdr_moisture", "MOISTURE"), val = (mVal > 0.1) and string.format("%.1f%%", mVal) or "--",
              txtCol = mTxtCol, barR = (mVal > 0.1) and (mVal / moistMax) or 0, barCol = mFillCol, icon = "moisture" },
            { lbl = tr("rhm_oem_dew", "Dew"),     val = string.format("%d%%", dewPct),   txtCol = C_TXT.white, barR = dewPct / 100, barCol = C_FILL.cyan, icon = "tab_moisture" },
            { lbl = tr("rhm_oem_air", "Air"),     val = string.format("%s%.0f°C", tempC > 0 and "+" or "", tempC), txtCol = C_TXT.white, barR = tempRatio, barCol = tempCol, icon = nil },
            { lbl = tr("rhm_oem_dry_idx", "Dryness"), val = string.format("%d%%", math.floor(math.max(0, math.min(1, dryIdx)) * 100 + 0.5)),
              txtCol = (dryIdx > 0.15) and C_TXT.orange or C_TXT.text, barR = dryIdx, barCol = C_FILL.orange, icon = nil },
        }
    end

    for i, item in ipairs(tiles) do
        local txArt = 34 + (i - 1) * 186
        local tx, ty, tw, th = oemRect(gui, txArt, 160, 176, 88)
        drawCard(gui, tx, ty, tw, th, C_FILL.cardInner, nil, 5)
        local lblOff = 14
        if item.icon then
            drawIconCentered(gui, item.icon, tx + (20 / 176) * tw, ty + th * 0.77, 15, item.barCol, fScale)
            lblOff = 34
        end
        drawTextAt(tx + (lblOff / 176) * tw, ty + th * 0.71, 9.6 * fScale, item.lbl, C_TXT.dim, RenderText.ALIGN_LEFT, true)
        drawTextAt(tx + (14 / 176) * tw, ty + th * 0.36, 19.0 * fScale, item.val, item.txtCol, RenderText.ALIGN_LEFT, true)
        drawMiniBar(gui, txArt + 14, 228, 148, 6, item.barR, item.barCol)
    end

    -- Bottom Forecast Recessed Bar (34, 260, 734, 34)
    local fbx, fby, fbw, fbh = oemRect(gui, 34, 260, 734, 34)
    drawCard(gui, fbx, fby, fbw, fbh, C_FILL.cardInner, nil, 5)
    local fc = getCachedForecast(gui, gui.activeVehicle, memory and memory.currentCrop, machineType, d.isPickup, mVal, mLimit)
    drawTextAt(fbx + (14 / 734) * fbw, fby + (fbh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, tr("rhm_oem_forecast_18h", "18h Window Forecast"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(fbx + fbw - (14 / 734) * fbw, fby + (fbh - 10.5 * fScale * 0.72) * 0.5, 10.5 * fScale, formatForecastText(fc), C_TXT.cyan, RenderText.ALIGN_RIGHT, true)

    -- ── Bottom Left Card: Power Balance & Fuel (16, 318, 379, 234) ──
    local px, py, pw, ph = oemRect(gui, 16, 318, 379, 234)
    drawCard(gui, px, py, pw, ph, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)
    local lc = spec and spec.loadCalculator
    local pBase = (d.powerBaseHp and d.powerBaseHp > 0 and d.powerBaseHp) or (lc and lc.lastPowerBase) or 0
    local pHdr = (d.powerHeaderHp and d.powerHeaderHp > 0 and d.powerHeaderHp) or (lc and lc.lastPowerHeader) or 0
    local pProc = (d.powerProcessHp and d.powerProcessHp > 0 and d.powerProcessHp) or (lc and lc.lastPowerProcess) or 0
    local pChop = (d.chopperPowerHp and d.chopperPowerHp > 0 and d.chopperPowerHp) or (lc and lc.lastPowerChopper) or 0
    local pSoil = (d.powerSoilHp and d.powerSoilHp > 0 and d.powerSoilHp) or (lc and lc.lastPowerSoil) or 0
    local pTot = pBase + pHdr + pProc + pChop + pSoil
    local effHp = (d.effectiveHp and d.effectiveHp > 0 and d.effectiveHp)
        or (lc and lc.lastEffectiveHp and lc.lastEffectiveHp > 0 and lc.lastEffectiveHp)
        or (lc and lc.getEnginePowerHp and gui.activeVehicle and lc:getEnginePowerHp(gui.activeVehicle)) or 1
    local combineWearPct, cutterWearPct, fuelLh = getMachineWearAndFuel(gui.activeVehicle)
    fuelLh = getSmoothedFuelLh(gui, gui.activeVehicle, fuelLh)

    local phx, phy, phw, phh = oemRect(gui, 30, 330, 349, 20)
    drawIconCentered(gui, "load", phx + (10 * fScale) * ((g_screenHeight or 1080) / (g_screenWidth or 1920)), phy + phh * 0.5, 16, C_FILL.lime, fScale)
    drawTextAt(phx + (26 * fScale) * ((g_screenHeight or 1080) / (g_screenWidth or 1920)),
        phy + (phh - 10.8 * fScale * 0.72) * 0.5, 10.8 * fScale,
        string.upper(tr("rhm_oem_power_balance", "POWER BALANCE")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    drawTextAt(phx + phw, phy + (phh - 11.2 * fScale * 0.72) * 0.5, 11.2 * fScale, string.format("%.0f / %.0f HP", pTot, effHp), C_TXT.white, RenderText.ALIGN_RIGHT, true)

    -- Thick 20px stacked HP capsule bar + targetEngineLoad tick (visible empty track even at 0 HP)
    local sbx2, sby2, sbw2, sbh2 = oemRect(gui, 30, 362, 349, 20)
    drawCapsuleBar(gui, sbx2, sby2, sbw2, sbh2, C_FILL.trackEmpty, true, true)
    local denom = math.max(pTot, effHp, 1)
    local swPx = g_screenWidth or 1920
    local barStartPx = math.floor(sbx2 * swPx + 0.5)
    local barWidthPx = math.max(1, math.floor(sbw2 * swPx + 0.5))
    local firstSeg, lastSeg = 0, 0
    if pBase > 0.2 then if firstSeg == 0 then firstSeg = 1 end lastSeg = 1 end
    if pHdr  > 0.2 then if firstSeg == 0 then firstSeg = 2 end lastSeg = 2 end
    if pProc > 0.2 then if firstSeg == 0 then firstSeg = 3 end lastSeg = 3 end
    if pChop > 0.2 then if firstSeg == 0 then firstSeg = 4 end lastSeg = 4 end
    if pSoil > 0.2 then if firstSeg == 0 then firstSeg = 5 end lastSeg = 5 end

    local curHp = 0
    local prevEndPx = barStartPx
    local function drawSeg(idx, hp, col)
        if hp <= 0.2 then return end
        curHp = curHp + hp
        local endPx = barStartPx + math.min(barWidthPx, math.floor((curHp / denom) * barWidthPx + 0.5))
        local segWpx = endPx - prevEndPx
        if segWpx >= 1 then
            drawCapsuleBar(gui, prevEndPx / swPx, sby2, segWpx / swPx, sbh2, col, idx == firstSeg, idx == lastSeg)
            prevEndPx = endPx
        end
    end
    drawSeg(1, pBase, C_FILL.graySeg)
    drawSeg(2, pHdr,  C_FILL.cyan)
    drawSeg(3, pProc, C_FILL.lime)
    drawSeg(4, pChop, C_FILL.amber)
    drawSeg(5, pSoil, C_FILL.orange)

    local targetLoad = (memory and memory.currentSettings and memory.currentSettings.targetEngineLoad) or 90
    local tgtRatio = math.max(0, math.min(1, ((targetLoad / 100) * effHp) / denom))
    drawTickMarker(gui, sbx2 + tgtRatio * sbw2, sby2, sbh2, C_FILL.white, 3)

    -- Machine-Specific 2x2 Mini-Tiles (NEVER show Soil: 0 HP on grain combines!)
    local pTiles = {
        { lbl = tr("rhm_oem_p_base", "Base"),   hp = pBase, col = C_FILL.graySeg },
        { lbl = tr("rhm_oem_p_hdr", "Header"),  hp = pHdr,  col = C_FILL.cyan },
        { lbl = getProcessLabel(machineType),   hp = pProc, col = C_FILL.lime },
    }
    if machineType == "grain" or pChop > 0.1 then
        table.insert(pTiles, { lbl = tr("rhm_oem_chopper", "Chopper"), hp = pChop, col = C_FILL.amber })
    elseif isRoot or pSoil > 0.1 then
        table.insert(pTiles, { lbl = tr("rhm_oem_soil", "Soil"), hp = pSoil, col = C_FILL.orange })
    end

    for i, item in ipairs(pTiles) do
        local colIdx = (i - 1) % 2
        local rowIdx = math.floor((i - 1) / 2)
        local txArt = 30 + colIdx * 180
        local tyArt = 394 + rowIdx * 58
        local tx, ty, tw, th = oemRect(gui, txArt, tyArt, 169, 48)
        drawCard(gui, tx, ty, tw, th, C_FILL.cardInner, nil, 5)
        local ax, ay, aw, ah = oemRect(gui, txArt + 7, tyArt + 9, 3, 30)
        gui:drawRect(ax, ay, aw, ah, item.col)
        local share = (pTot > 0.1) and math.floor((item.hp / pTot) * 100 + 0.5) or 0
        drawTextAt(tx + (18 / 169) * tw, ty + th * 0.62, 9.2 * fScale, item.lbl, C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(tx + tw - (10 / 169) * tw, ty + th * 0.62, 9.0 * fScale, string.format("%d%%", share), C_TXT.muted, RenderText.ALIGN_RIGHT, true)
        drawTextAt(tx + (18 / 169) * tw, ty + th * 0.20, 12.8 * fScale, string.format("%.0f HP", item.hp), C_TXT.white, RenderText.ALIGN_LEFT, true)
    end

    -- Bottom Live Fuel Consumption row
    local fdivx, fdivy, fdivw, fdivh = oemRect(gui, 30, 508, 349, 1)
    gui:drawRect(fdivx, fdivy, fdivw, fdivh, C_FILL.divider)
    local flx, fly, flw, flh = oemRect(gui, 30, 514, 349, 28)
    drawTextAt(flx, fly + (flh - 10.0 * fScale * 0.72) * 0.5, 10.0 * fScale, tr("rhm_fuel_consumption", "Fuel Consumption"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
    drawTextAt(flx + flw, fly + (flh - 11.5 * fScale * 0.72) * 0.5, 11.5 * fScale, string.format("%.1f l/h", fuelLh), C_TXT.limeBright, RenderText.ALIGN_RIGHT, true)

    -- ── Bottom Right Card: Slope, Weeds & Wear (407, 318, 379, 234) ──
    local wx, wy, ww, wh = oemRect(gui, 407, 318, 379, 234)
    drawCard(gui, wx, wy, ww, wh, C_FILL.cardBg, C_FILL.cardBrd, 6, 1)

    local whx, why, whw, whh = oemRect(gui, 421, 330, 349, 20)
    drawIconCentered(gui, "weed", whx + (10 * fScale) * ((g_screenHeight or 1080) / (g_screenWidth or 1920)), why + whh * 0.5, 16, C_FILL.lime, fScale)
    drawTextAt(whx + (26 * fScale) * ((g_screenHeight or 1080) / (g_screenWidth or 1920)),
        why + (whh - 10.8 * fScale * 0.72) * 0.5, 10.8 * fScale,
        string.upper(tr("rhm_oem_field_mech", "SLOPE, WEEDS & WEAR")), C_TXT.dim, RenderText.ALIGN_LEFT, true)
    if (lc and lc.hasSlopeCompensation) or (gui.activeVehicle and gui.activeVehicle.spec_slopeCompensation ~= nil) then
        local alx, aly, alw, alh = oemRect(gui, 682, 329, 88, 20)
        drawCard(gui, alx, aly, alw, alh, C_FILL.limeDarkBg, nil, 4)
        drawTextAt(alx + alw * 0.5, aly + (alh - 8.8 * fScale * 0.72) * 0.5, 8.8 * fScale, "AUTO-LEVEL", C_TXT.limeBright, RenderText.ALIGN_CENTER, true)
    end

    local rollDeg = (d.bodyRollDeg ~= nil and d.bodyRollDeg ~= 0 and d.bodyRollDeg) or (lc and lc.smoothedBodyRollDeg) or 0
    local pitchDeg = (d.bodyPitchDeg ~= nil and d.bodyPitchDeg ~= 0 and d.bodyPitchDeg) or (lc and lc.smoothedBodyPitchDeg) or 0
    local weedPct = ((d.weedRatio) or 0) * 100
    if lc and lc.calculateWearLoss and gui.activeVehicle and ((not gui.activeVehicle.isServer) or ((lc.cutterWearLoss or 0) == 0 and (lc.combineWearLoss or 0) == 0)) then
        lc:calculateWearLoss(gui.activeVehicle)
    end
    local cWearLoss = (lc and lc.cutterWearLoss) or 0
    local mWearLoss = (lc and lc.combineWearLoss) or 0
    local unitWearLbl = (machineType == "grain") and tr("rhm_oem_wear_thresher", "Thresher Wear") or tr("rhm_oem_wear_unit", "Unit Wear")

    local function wearBarCol(pct)
        if pct >= 55 then return C_FILL.red end
        if pct >= 25 then return C_FILL.amber end
        return C_FILL.lime
    end

    -- Tile 1: Roll / Pitch with center-zero tilt bar (-15..+15°)
    do
        local txArt, tyArt = 421, 364
        local tx, ty, tw, th = oemRect(gui, txArt, tyArt, 169, 82)
        drawCard(gui, tx, ty, tw, th, C_FILL.cardInner, nil, 5)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.72, 9.2 * fScale, tr("rhm_oem_roll_pitch", "Roll / Pitch"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.38, 15.5 * fScale, string.format("%.1f° / %.1f°", rollDeg, pitchDeg), C_TXT.white, RenderText.ALIGN_LEFT, true)
        local tbx, tby, tbw, tbh = oemRect(gui, txArt + 12, tyArt + 64, 145, 6)
        drawCapsuleBar(gui, tbx, tby, tbw, tbh, C_FILL.trackBg, true, true)
        local centerR = 0.5 + math.max(-0.5, math.min(0.5, rollDeg / 30.0))
        local fillCol = (math.abs(rollDeg) >= 8) and C_FILL.amber or C_FILL.cyan
        local x0 = math.min(0.5, centerR)
        local x1 = math.max(0.5, centerR)
        if (x1 - x0) > 0.01 then
            drawCapsuleBar(gui, tbx + x0 * tbw, tby, (x1 - x0) * tbw, tbh, fillCol, true, true)
        end
        drawTickMarker(gui, tbx + tbw * 0.5, tby, tbh, C_FILL.iconLight, 2)
    end

    -- Tile 2: Weeds with density bar (0..50%)
    do
        local txArt, tyArt = 601, 364
        local tx, ty, tw, th = oemRect(gui, txArt, tyArt, 169, 82)
        drawCard(gui, tx, ty, tw, th, C_FILL.cardInner, nil, 5)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.72, 9.2 * fScale, tr("rhm_hud_hdr_weed", "WEEDS"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.38, 15.5 * fScale, string.format("%.1f%%", weedPct), (weedPct > 6) and C_TXT.amber or C_TXT.white, RenderText.ALIGN_LEFT, true)
        drawMiniBar(gui, txArt + 12, tyArt + 64, 145, 6, weedPct / 50.0, (weedPct > 15) and C_FILL.red or ((weedPct > 6) and C_FILL.amber or C_FILL.lime))
    end

    -- Tile 3: Cutter Wear (real damage % top-right + loss % middle + bar)
    do
        local txArt, tyArt = 421, 456
        local tx, ty, tw, th = oemRect(gui, txArt, tyArt, 169, 82)
        drawCard(gui, tx, ty, tw, th, C_FILL.cardInner, nil, 5)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.72, 9.2 * fScale, tr("rhm_oem_wear_cutter", "Cutter Wear"), C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(tx + tw - (12 / 169) * tw, ty + th * 0.72, 9.2 * fScale, string.format("%.0f%%", cutterWearPct), (cutterWearPct >= 25) and C_TXT.amber or C_TXT.muted, RenderText.ALIGN_RIGHT, true)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.38, 15.5 * fScale, string.format("+%.2f%%", cWearLoss), C_TXT.white, RenderText.ALIGN_LEFT, true)
        drawMiniBar(gui, txArt + 12, tyArt + 64, 145, 6, cutterWearPct / 100.0, wearBarCol(cutterWearPct))
    end

    -- Tile 4: Thresher / Unit Wear (real damage % top-right + loss % middle + bar)
    do
        local txArt, tyArt = 601, 456
        local tx, ty, tw, th = oemRect(gui, txArt, tyArt, 169, 82)
        drawCard(gui, tx, ty, tw, th, C_FILL.cardInner, nil, 5)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.72, 9.2 * fScale, unitWearLbl, C_TXT.dim, RenderText.ALIGN_LEFT, false)
        drawTextAt(tx + tw - (12 / 169) * tw, ty + th * 0.72, 9.2 * fScale,
            string.format("%.0f%%", combineWearPct), (combineWearPct >= 25) and C_TXT.amber or C_TXT.muted, RenderText.ALIGN_RIGHT, true)
        drawTextAt(tx + (12 / 169) * tw, ty + th * 0.38, 15.5 * fScale, string.format("+%.2f%%", mWearLoss), C_TXT.white, RenderText.ALIGN_LEFT, true)
        drawMiniBar(gui, txArt + 12, tyArt + 64, 145, 6, combineWearPct / 100.0, wearBarCol(combineWearPct))
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- TAB 4: PROFILES (ПРОФІЛІ)
-- ──────────────────────────────────────────────────────────────────────────────
local function drawProfilesTab(gui, memory, machineType, packageLevel, isStrictTier, fScale)
    local pm = g_realisticHarvestManager and g_realisticHarvestManager.profileManager
    local filterMode = gui.oemProfileFilter or 1
    local curCrop = memory and memory.currentCrop
    local cropFilter = (filterMode == 2 and curCrop) and curCrop or nil
    local profiles = {}
    if pm and pm.getDisplayProfiles then
        profiles = pm:getDisplayProfiles(cropFilter, machineType, gui.activeVehicle)
    elseif pm and pm.getNamedProfiles then
        for _, pr in ipairs(pm:getNamedProfiles(cropFilter)) do
            table.insert(profiles, pr)
        end
    end

    drawOemButton(gui, 16, 68, 122, 32, tr("rhm_oem_filter_all", "All Profiles"), function()
        gui.oemProfileFilter = 1
        gui.profileScrollOffset = 0
        gui.selectedProfileIndex = 1
    end, (filterMode == 1) and C_FILL.lime or C_FILL.btnBg, (filterMode == 1) and C_FILL.lime or C_FILL.btnBrd, (filterMode == 1) and C_TXT.darkTxt or C_TXT.text, 10.5, fScale,
        (filterMode == 1) and C_FILL.limeHover or C_FILL.btnHover, (filterMode == 1) and C_FILL.limeHover or C_FILL.btnHoverBrd, (filterMode == 1) and C_TXT.darkTxt or C_TXT.white)

    drawOemButton(gui, 146, 68, 152, 32, tr("rhm_oem_filter_crop", "Current Crop"), function()
        gui.oemProfileFilter = 2
        gui.profileScrollOffset = 0
        gui.selectedProfileIndex = 1
    end, (filterMode == 2) and C_FILL.lime or C_FILL.btnBg, (filterMode == 2) and C_FILL.lime or C_FILL.btnBrd, (filterMode == 2) and C_TXT.darkTxt or C_TXT.text, 10.5, fScale,
        (filterMode == 2) and C_FILL.limeHover or C_FILL.btnHover, (filterMode == 2) and C_FILL.limeHover or C_FILL.btnHoverBrd, (filterMode == 2) and C_TXT.darkTxt or C_TXT.white)

    if (not isStrictTier) or packageLevel >= 2 then
        drawOemButton(gui, 592, 68, 194, 32, "+ " .. tr("rhm_ui_btn_save_profile", "SAVE PROFILE"), function()
            gui:openSaveProfileDialog(memory)
        end, C_FILL.lime, C_FILL.lime, C_TXT.darkTxt, 10.5, fScale, C_FILL.limeHover, C_FILL.limeHover, C_TXT.darkTxt)
    else
        local sx, sy, sw, sh = oemRect(gui, 592, 68, 194, 32)
        drawCard(gui, sx, sy, sw, sh, C_FILL.btnDisabledBg, C_FILL.cardBrd, 5, 1)
        drawTextAt(sx + sw * 0.5, sy + (sh - 9.4 * fScale * 0.72) * 0.5, 9.4 * fScale, tr("rhm_ui_btn_save_locked", "SAVE [T2]"), C_TXT.muted, RenderText.ALIGN_CENTER, true)
    end

    -- Clean borderless container (no triple-nested boxes!)
    local lx, ly, lw, lh = oemRect(gui, 16, 110, 770, 442)
    drawCard(gui, lx, ly, lw, lh, C_FILL.cardBg, nil, 6)

    if #profiles == 0 then
        drawIconCentered(gui, "tab_trip", lx + lw * 0.5, ly + lh * 0.57, 44, C_FILL.iconDim, fScale)
        drawTextAt(lx + lw * 0.5, ly + lh * 0.44, 12.5 * fScale, tr("rhm_oem_no_profiles", "No saved profiles yet."), C_TXT.dim, RenderText.ALIGN_CENTER, false)
        return
    end

    local cols = 2
    local visibleRows = 4
    local maxVisible = cols * visibleRows
    local totalRows = math.ceil(#profiles / cols)
    local maxOffset = math.max(0, totalRows - visibleRows)
    local scrollOff = math.max(0, math.min(maxOffset, gui.profileScrollOffset or 0))
    gui.profileScrollOffset = scrollOff

    local cardW = 358
    local cardH = 92
    local gapX = 14
    local gapY = 12
    local startIdx = scrollOff * cols + 1
    local endIdx = math.min(#profiles, startIdx + maxVisible - 1)

    for i = startIdx, endIdx do
        local pr = profiles[i]
        local localSlot = i - startIdx
        local cIdx = localSlot % cols
        local rIdx = math.floor(localSlot / cols)
        local px = 28 + cIdx * (cardW + gapX)
        local py = 124 + rIdx * (cardH + gapY)
        local rx, ry, rw, rh = oemRect(gui, px, py, cardW, cardH)
        local isSel = (gui.selectedProfileIndex == i)
        local cardHov = gui:checkHover(rx, ry, rw, rh)
        local cBg = isSel and (cardHov and C_FILL.limeDarkHover or C_FILL.limeDarkBg) or (cardHov and C_FILL.btnHover or C_FILL.cardInner)
        local cBrd = isSel and C_FILL.limeDarkBrd or (cardHov and C_FILL.btnHoverBrd or C_FILL.cardBrd)
        drawCard(gui, rx, ry, rw, rh, cBg, cBrd, 6, 1)

        local pName = tostring(pr.name or pr.cropName or "Preset")
        local isFactory = (pr.isFactory == true)
        local cropDisp = tostring(pr.cropName or "")
        if RHM_CombineSettingsDatabase and RHM_CombineSettingsDatabase.getCropDisplayName and pr.cropName then
            cropDisp = RHM_CombineSettingsDatabase:getCropDisplayName(pr.cropName)
        end
        drawTextAt(rx + rw * 0.04, ry + rh * 0.70, 11.2 * fScale, utf8FitText(pName, rw * 0.62, 11.2 * fScale, true), C_TXT.white, RenderText.ALIGN_LEFT, true)

        local bx0, by0, bw0, bh0 = oemRect(gui, px + 246, py + 12, 100, 20)
        drawCard(gui, bx0, by0, bw0, bh0, isFactory and C_FILL.cyanBadgeBg or (isSel and C_FILL.limeDarkBg or C_FILL.btnBg), nil, 4)
        local badgeTxt = isFactory and tr("rhm_oem_badge_factory", "FACTORY") or cropDisp
        drawTextAt(bx0 + bw0 * 0.5, by0 + (bh0 - 9.6 * fScale * 0.72) * 0.5, 9.6 * fScale,
            utf8FitText(badgeTxt, bw0 * 0.90, 9.6 * fScale, true),
            isFactory and C_TXT.cyan or (isSel and C_TXT.limeBright or C_TXT.text), RenderText.ALIGN_CENTER, true)

        local s = pr.settings or {}
        local pMType = pr.machineType or machineType or "grain"
        local sumStr = string.format("%s · %s · %s",
            formatParamPhys(pMType, "rotor", s.rotor or 50),
            formatParamPhys(pMType, "feeder", s.feeder or 50),
            formatParamPhys(pMType, "fan", s.fan or 50))
        drawTextAt(rx + rw * 0.04, ry + rh * 0.44, 10.2 * fScale, utf8FitText(sumStr, rw * 0.92, 10.2 * fScale, false), C_TXT.dim, RenderText.ALIGN_LEFT, false)

        drawOemButton(gui, px + 12, py + 54, isFactory and 334 or 102, 28, tr("rhm_oem_load", "Load"), function()
            gui.selectedProfileIndex = i
            if memory and memory.applySettingsProfile then
                memory:applySettingsProfile(pr.settings, pr.cropName)
            end
            if RHM_NotificationManager and RHM_NotificationManager.INSTANCE then
                RHM_NotificationManager.INSTANCE:showNotification("Realistic Harvesting",
                    string.format(tr("rhm_msg_profile_loaded", "Loaded: %s"), tostring(pr.name or pr.cropName)), 3000)
            end
            gui.oemTab = 2
        end, C_FILL.btnBg, C_FILL.btnBrd, C_TXT.white, 10.0, fScale, C_FILL.limeDarkHover, C_FILL.lime, C_TXT.limeBright)

        if not isFactory then
            drawOemButton(gui, px + 122, py + 54, 110, 28, tr("rhm_oem_update", "Update"), function()
                if pm and memory and memory.saveCurrentProfileNamed then
                    memory:saveCurrentProfileNamed(tostring(pr.name or pr.cropName), tostring(pr.cropName or memory.currentCrop))
                end
            end, C_FILL.btnBg, C_FILL.btnBrd, C_TXT.text, 10.0, fScale, C_FILL.btnHover, C_FILL.btnHoverBrd, C_TXT.white)

            drawOemButton(gui, px + 240, py + 54, 106, 28, tr("rhm_ui_profile_delete", "Delete"), function()
                if pm and pr.id ~= nil then
                    pm:deleteNamedProfile(pr.id)
                    if gui.selectedProfileIndex and gui.selectedProfileIndex > 1 then
                        gui.selectedProfileIndex = gui.selectedProfileIndex - 1
                    end
                end
            end, C_FILL.redBg, C_FILL.redBrd, C_TXT.white, 10.0, fScale, C_FILL.redHover, C_FILL.red, C_TXT.white)
        end

        -- Card selection click (registered AFTER inner buttons so buttons keep priority)
        registerBtn(gui, rx, ry, rw, rh, function()
            gui.selectedProfileIndex = i
        end)
    end

    if maxOffset > 0 then
        local trX, trY, trW, trH = oemRect(gui, 770, 124, 8, 414)
        drawCard(gui, trX, trY, trW, trH, C_FILL.trackBg, nil, 4)
        local ratio = math.max(0.15, visibleRows / totalRows)
        local thH = trH * ratio
        local posRatio = scrollOff / maxOffset
        local thY = trY + (trH - thH) * (1.0 - posRatio)
        drawCard(gui, trX, thY, trW, thH, C_FILL.lime, nil, 4)
        gui.profileScrollbar = { x = trX, y = trY, w = trW, h = trH, thumbY = thY, thumbH = thH, maxOffset = maxOffset }
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- BOTTOM 4-TAB DOCK (directly on tablet_mini_chassis #191919, zero outer box!)
-- ──────────────────────────────────────────────────────────────────────────────
local DOCK_TABS = {
    { id = 1, icon = "tab_overview",    key = "rhm_oem_tab_run",      def = "HARVEST" },
    { id = 2, icon = "tab_calibration", key = "rhm_oem_tab_settings", def = "SETTINGS" },
    { id = 3, icon = "tab_moisture",    key = "rhm_oem_tab_systems",  def = "SYSTEMS" },
    { id = 4, icon = "tab_trip",        key = "rhm_oem_tab_profiles", def = "PROFILES" },
}

local function drawDock(gui, fScale)
    drawDivider(gui, 18, 560, 766)

    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local active = gui.oemTab or 1
    local btnW = 186
    local gap = 8
    local fs = 11.0 * fScale
    local iconSzPx = 20
    local iconW = (iconSzPx * fScale) * (sh / sw)
    local iconGap = 8 / sw

    for i, tab in ipairs(DOCK_TABS) do
        local bx = 17 + (i - 1) * (btnW + gap)
        local rx, ry, rw, rh = oemRect(gui, bx, 570, btnW, 44)
        local isAct = (active == tab.id)
        local hov = gui:checkHover(rx, ry, rw, rh)
        local fill = isAct and (hov and C_FILL.limeHover or C_FILL.lime) or (hov and C_FILL.btnHover or C_FILL.btnBg)
        local brd = isAct and (hov and C_FILL.limeHover or C_FILL.lime) or (hov and C_FILL.btnHoverBrd or C_FILL.btnBrd)
        local txtFg = isAct and C_TXT.darkTxt or (hov and C_TXT.white or C_TXT.text)
        local iconFg = isAct and C_FILL.iconDark or (hov and C_FILL.white or C_FILL.iconLight)

        drawCard(gui, rx, ry, rw, rh, fill, brd, 6, 1)

        local label = string.upper(tr(tab.key, tab.def))
        setTextBold(true)
        local textW = getTextWidth(fs, label)
        local totalW = iconW + iconGap + textW
        local startX = rx + (rw - totalW) * 0.5

        drawIconCentered(gui, tab.icon, startX + iconW * 0.5, ry + rh * 0.5, iconSzPx, iconFg, fScale)
        drawTextAt(startX + iconW + iconGap, ry + (rh - fs * 0.72) * 0.5, fs, label, txtFg, RenderText.ALIGN_LEFT, true)

        registerBtn(gui, rx, ry, rw, rh, function()
            gui.oemTab = tab.id
        end)
    end
end

-- ──────────────────────────────────────────────────────────────────────────────
-- PUBLIC ENTRY POINT
-- ──────────────────────────────────────────────────────────────────────────────
function RHM_CombineOEMTerminal.draw(gui, spec, memory, activeParams, machineType, packageLevel, cachedCropSettings, harvestContext, theme)
    local fScale = gui.ui.h / ART_H
    local isStrictTier = not (g_realisticHarvestManager and g_realisticHarvestManager.settings
        and g_realisticHarvestManager.settings.tierProgressionMode == 2)
    local orderedParams = orderParamsForDisplay(machineType, activeParams)

    -- 1. Native Rugged Hardware Chassis (9-slice tablet_mini_chassis from rhm_atlas.dds, #191919 interior)
    local chX, chY, chW, chH = oemRect(gui, 0, 0, ART_W, ART_H)
    local _, _, cW, cH = oemRect(gui, 0, 0, 12, 12)
    if not (gui.drawChassis9Slice and gui:drawChassis9Slice(chX, chY, chW, chH, cW, cH)) then
        drawCard(gui, chX, chY, chW, chH, C_FILL.chassis, C_FILL.chassisBrd, 10, 1)
        local scX, scY, scW, scH = oemRect(gui, 6, 6, ART_W - 12, ART_H - 12)
        drawCard(gui, scX, scY, scW, scH, C_FILL.screen, C_FILL.cardBrd, 8, 1)
    end

    -- 2. Borderless Header Bar
    drawHeader(gui, packageLevel, fScale)

    -- 3. Active Page Body (suppressed while Save Profile modal is open)
    if not gui.isSaveModalOpen then
        local tab = gui.oemTab or 1
        if tab == 1 then
            drawRunTab(gui, spec, memory, orderedParams, machineType, packageLevel, cachedCropSettings, harvestContext, isStrictTier, fScale)
        elseif tab == 2 then
            drawSettingsTab(gui, spec, memory, orderedParams, machineType, packageLevel, cachedCropSettings, harvestContext, isStrictTier, fScale)
        elseif tab == 3 then
            drawSystemsTab(gui, spec, memory, machineType, packageLevel, isStrictTier, fScale)
        else
            drawProfilesTab(gui, memory, machineType, packageLevel, isStrictTier, fScale)
        end
    end

    -- 4. Borderless Bottom 4-Tab Dock
    drawDock(gui, fScale)

    if gui and gui._resetTextState then
        gui:_resetTextState()
    end
end

rhm_log("RHM [UI]: [OK] RHM_CombineOEMTerminal (802x640 matte charcoal polish) loaded")
