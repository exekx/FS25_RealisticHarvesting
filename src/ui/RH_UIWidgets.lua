-- EN: Shared zero-allocation UI rendering, atlas 9-slice, UTF-8 text, and geometry primitives.
--     Reused by Combine Terminal, Save Profile Modal, Clog Clearing HUD, and future overlays.
-- UA: Спільні примітиви рендерингу UI без алокацій у циклах: 9-slice атлас, UTF-8 текст та геометрія.
--     Використовуються терміналом комбайна, модалкою збереження, HUD прочищення та іншими оверлеями.

RH_UIWidgets = {}
RH_UIWidgets.ATLAS_SIZE_1024 = { 1024, 1024 }

local resolveColorRGBA = RH_UITheme.resolveColorRGBA
local UNIT_UVS = RH_UITheme.UNIT_UVS

-- ---------------------------------------------------------------------------
-- Localization & Text State
-- ---------------------------------------------------------------------------

function RH_UIWidgets.tr(key, fallback)
    if g_i18n and g_i18n:hasText(key) then
        return g_i18n:getText(key)
    end
    return fallback
end

function RH_UIWidgets.resetTextState()
    setTextBold(false)
    setTextColor(1, 1, 1, 1)
    setTextAlignment(RenderText.ALIGN_LEFT)
    if setTextVerticalAlignment ~= nil and RenderText ~= nil and RenderText.VERTICAL_ALIGN_BASELINE ~= nil then
        setTextVerticalAlignment(RenderText.VERTICAL_ALIGN_BASELINE)
    end
    if setTextWrapWidth ~= nil then
        setTextWrapWidth(0)
    end
    if setTextLineHeightScale ~= nil and RenderText ~= nil and RenderText.DEFAULT_LINE_HEIGHT_SCALE ~= nil then
        setTextLineHeightScale(RenderText.DEFAULT_LINE_HEIGHT_SCALE)
    end
    if setTextLineBounds ~= nil then
        setTextLineBounds(0, 0)
    end
    if setTextFirstLineIndentation ~= nil then
        setTextFirstLineIndentation(0)
    end
    if setTextClipArea ~= nil then
        setTextClipArea(0, 0, 1, 1)
    end
end

function RH_UIWidgets.safeSetTextColor(color, defAlpha)
    local r, g, b, a = resolveColorRGBA(color, defAlpha or 1.0)
    setTextColor(r, g, b, a)
end

function RH_UIWidgets.drawTextAt(x, y, size, str, color, align, bold)
    setTextAlignment(align or RenderText.ALIGN_LEFT)
    setTextBold(bold == true)
    local col = color or RH_UITheme.TXT.white
    setTextColor(col[1], col[2], col[3], col[4] or 1.0)
    renderText(x, y, size, tostring(str or ""))
end

-- UTF-8-safe character counting, truncation, and binary-search width fitting
function RH_UIWidgets.utf8CharBounds(s, charCount)
    if charCount ~= nil and charCount <= 0 then
        return 0
    end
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

function RH_UIWidgets.utf8Truncate(s, maxChars)
    if not s or maxChars <= 0 then return "" end
    local total = RH_UIWidgets.utf8CharBounds(s, nil)
    if total <= maxChars then return s end
    local byteEnd = RH_UIWidgets.utf8CharBounds(s, math.max(1, maxChars - 1))
    return string.sub(s, 1, byteEnd) .. "…"
end

function RH_UIWidgets.utf8FitText(s, maxW, fontSize, bold)
    if not s or s == "" or maxW <= 0 then return s or "" end
    if getTextWidth == nil or setTextBold == nil then
        return RH_UIWidgets.utf8Truncate(s, 22)
    end
    setTextBold(bold == true)
    if getTextWidth(fontSize, s) <= maxW then
        setTextBold(false)
        return s
    end
    local total = RH_UIWidgets.utf8CharBounds(s, nil)
    local lo, hi, best = 1, total, "…"
    while lo <= hi do
        local mid = math.floor((lo + hi) * 0.5)
        local cand = string.sub(s, 1, RH_UIWidgets.utf8CharBounds(s, mid)) .. "…"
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

-- ---------------------------------------------------------------------------
-- Shared Atlas UV Factories
-- ---------------------------------------------------------------------------

local ROUNDED_PANEL_COORDS = {
    topLeft     = {  0, 384,  5,  5 },
    top         = {  5, 384, 54,  5 },
    topRight    = { 59, 384,  5,  5 },
    left        = {  0, 389,  5, 54 },
    center      = {  5, 389, 54, 54 },
    right       = { 59, 389,  5, 54 },
    bottomLeft  = {  0, 443,  5,  5 },
    bottom      = {  5, 443, 54,  5 },
    bottomRight = { 59, 443,  5,  5 },
}

local CHASSIS_COORDS = {
    chassis_tl = { 780, 784, 12, 12 },
    chassis_t  = { 792, 784, 40, 12 },
    chassis_tr = { 832, 784, 12, 12 },
    chassis_l  = { 780, 796, 12, 40 },
    chassis_c  = { 792, 796, 40, 40 },
    chassis_r  = { 832, 796, 12, 40 },
    chassis_bl = { 780, 836, 12, 12 },
    chassis_b  = { 792, 836, 40, 12 },
    chassis_br = { 832, 836, 12, 12 },
}

function RH_UIWidgets.createRoundedPanelUVs()
    local uvs = {}
    for key, coords in pairs(ROUNDED_PANEL_COORDS) do
        uvs[key] = GuiUtils.getUVs(coords, RH_UIWidgets.ATLAS_SIZE_1024)
    end
    return uvs
end

function RH_UIWidgets.createChassisUVs()
    local uvs = {}
    for key, coords in pairs(CHASSIS_COORDS) do
        uvs[key] = GuiUtils.getUVs(coords, RH_UIWidgets.ATLAS_SIZE_1024)
    end
    return uvs
end

-- ---------------------------------------------------------------------------
-- Zero-Allocation Slice & Primitive Drawing
-- ---------------------------------------------------------------------------

function RH_UIWidgets.renderSlice(overlay, sx, sy, sw, sh, uvs, r, g, b, a)
    if sw <= 0 or sh <= 0 or not overlay or not uvs then return end
    overlay:setPosition(sx, sy)
    overlay:setDimension(sw, sh)
    overlay:setUVs(uvs)
    overlay:setRotation(0, 0, 0)
    if r ~= nil then
        overlay:setColor(r, g or 1.0, b or 1.0, a or 1.0)
    end
    overlay:render()
end

function RH_UIWidgets.drawChassis9Slice(overlay, uvs, x, y, w, h, cW, cH, alpha)
    if not overlay or not uvs or not uvs.chassis_tl then return false end
    local midW = math.max(0, w - cW * 2)
    local midH = math.max(0, h - cH * 2)
    local a = alpha or 1.0
    local renderSlice = RH_UIWidgets.renderSlice

    renderSlice(overlay, x, y, cW, cH, uvs.chassis_bl, 1.0, 1.0, 1.0, a)
    renderSlice(overlay, x + cW, y, midW, cH, uvs.chassis_b, 1.0, 1.0, 1.0, a)
    renderSlice(overlay, x + cW + midW, y, cW, cH, uvs.chassis_br, 1.0, 1.0, 1.0, a)

    renderSlice(overlay, x, y + cH, cW, midH, uvs.chassis_l, 1.0, 1.0, 1.0, a)
    renderSlice(overlay, x + cW, y + cH, midW, midH, uvs.chassis_c, 1.0, 1.0, 1.0, a)
    renderSlice(overlay, x + cW + midW, y + cH, cW, midH, uvs.chassis_r, 1.0, 1.0, 1.0, a)

    renderSlice(overlay, x, y + cH + midH, cW, cH, uvs.chassis_tl, 1.0, 1.0, 1.0, a)
    renderSlice(overlay, x + cW, y + cH + midH, midW, cH, uvs.chassis_t, 1.0, 1.0, 1.0, a)
    renderSlice(overlay, x + cW + midW, y + cH + midH, cW, cH, uvs.chassis_tr, 1.0, 1.0, 1.0, a)
    return true
end

function RH_UIWidgets.drawRect(pixelOverlay, x, y, w, h, color)
    if not pixelOverlay or not color then return end
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local px = math.floor(x * screenW + 0.5) / screenW
    local py = math.floor(y * screenH + 0.5) / screenH
    local pw = math.max(math.floor(w * screenW + 0.5) / screenW, 1 / screenW)
    local ph = math.max(math.floor(h * screenH + 0.5) / screenH, 1 / screenH)

    local r, g, b, a = resolveColorRGBA(color, 1.0)
    pixelOverlay:setPosition(px, py)
    pixelOverlay:setDimension(pw, ph)
    pixelOverlay:setUVs(UNIT_UVS)
    pixelOverlay:setColor(r, g, b, a or 1.0)
    pixelOverlay:render()
end

function RH_UIWidgets.drawBorder(pixelOverlay, x, y, w, h, color, thicknessPx)
    if not pixelOverlay or not color then return end
    local r, g, b, a = resolveColorRGBA(color, 1.0)
    if (a or 1.0) <= 0.001 then return end

    thicknessPx = thicknessPx or 1
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local px = math.floor(x * screenW + 0.5) / screenW
    local py = math.floor(y * screenH + 0.5) / screenH
    local pw = math.max(math.floor(w * screenW + 0.5) / screenW, 1 / screenW)
    local ph = math.max(math.floor(h * screenH + 0.5) / screenH, 1 / screenH)
    local tW = thicknessPx / screenW
    local tH = thicknessPx / screenH

    pixelOverlay:setUVs(UNIT_UVS)
    pixelOverlay:setColor(r, g, b, a or 1.0)

    pixelOverlay:setPosition(px, py)
    pixelOverlay:setDimension(pw, tH)
    pixelOverlay:render()

    pixelOverlay:setPosition(px, py + ph - tH)
    pixelOverlay:setDimension(pw, tH)
    pixelOverlay:render()

    pixelOverlay:setPosition(px, py + tH)
    pixelOverlay:setDimension(tW, ph - 2 * tH)
    pixelOverlay:render()

    pixelOverlay:setPosition(px + pw - tW, py + tH)
    pixelOverlay:setDimension(tW, ph - 2 * tH)
    pixelOverlay:render()
end

function RH_UIWidgets.drawPanelBackground(roundedOverlay, roundedUVs, pixelOverlay, x, y, w, h, color, cornerSizePx)
    if not roundedOverlay or not roundedUVs then
        RH_UIWidgets.drawRect(pixelOverlay, x, y, w, h, color)
        return
    end

    local r, g, b, a = resolveColorRGBA(color, 0.85)
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local snappedX = math.floor(x * screenW + 0.5) / screenW
    local snappedY = math.floor(y * screenH + 0.5) / screenH
    local snappedW = math.max(math.floor(w * screenW + 0.5) / screenW, 1 / screenW)
    local snappedH = math.max(math.floor(h * screenH + 0.5) / screenH, 1 / screenH)

    local cornerPx = cornerSizePx or 5
    local cornerW = math.min(math.floor(cornerPx + 0.5) / screenW, snappedW * 0.5)
    local cornerH = math.min(math.floor(cornerPx + 0.5) / screenH, snappedH * 0.5)

    local leftX = snappedX
    local centerX = snappedX + cornerW
    local rightX = snappedX + snappedW - cornerW
    local bottomY = snappedY
    local centerY = snappedY + cornerH
    local topY = snappedY + snappedH - cornerH
    local centerW = math.max(rightX - centerX, 0)
    local centerH = math.max(topY - centerY, 0)

    roundedOverlay:setColor(r, g, b, a)
    local renderSlice = RH_UIWidgets.renderSlice
    renderSlice(roundedOverlay, leftX, bottomY, cornerW, cornerH, roundedUVs.bottomLeft)
    renderSlice(roundedOverlay, centerX, bottomY, centerW, cornerH, roundedUVs.bottom)
    renderSlice(roundedOverlay, rightX, bottomY, cornerW, cornerH, roundedUVs.bottomRight)
    renderSlice(roundedOverlay, leftX, centerY, cornerW, centerH, roundedUVs.left)
    renderSlice(roundedOverlay, centerX, centerY, centerW, centerH, roundedUVs.center)
    renderSlice(roundedOverlay, rightX, centerY, cornerW, centerH, roundedUVs.right)
    renderSlice(roundedOverlay, leftX, topY, cornerW, cornerH, roundedUVs.topLeft)
    renderSlice(roundedOverlay, centerX, topY, centerW, cornerH, roundedUVs.top)
    renderSlice(roundedOverlay, rightX, topY, cornerW, cornerH, roundedUVs.topRight)
end

function RH_UIWidgets.drawRoundedBox(roundedOverlay, roundedUVs, pixelOverlay, x, y, w, h, fillCol, borderCol, cornerPx, borderThicknessPx)
    cornerPx = cornerPx or 4
    if fillCol then
        RH_UIWidgets.drawPanelBackground(roundedOverlay, roundedUVs, pixelOverlay, x, y, w, h, fillCol, cornerPx)
    end
    if borderCol then
        RH_UIWidgets.drawBorder(pixelOverlay, x, y, w, h, borderCol, borderThicknessPx or 1)
    end
end

-- Rounded 9-slice card with opaque inset fill (zero wireframe corners, zero border bleed)
function RH_UIWidgets.drawCard(gui, rx, ry, rw, rh, fillCol, brdCol, radiusPx, borderPx)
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

-- Pixel-snapped stepped capsule bar (zero 9-slice pinch seams, zero allocations)
function RH_UIWidgets.drawCapsuleBar(gui, x, y, w, h, color, roundLeft, roundRight)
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

-- Dark-outlined tick marker matching slider_tick silhouette (zero allocations)
function RH_UIWidgets.drawTickMarker(gui, centerX, barY, barH, fillCol, overArtPx, artW, artH)
    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local pxW = 1 / sw
    local pxH = 1 / sh
    local aW = artW or 802
    local aH = artH or 640
    local brdPx = math.max(1, math.floor((gui.ui.w * sw) / aW + 0.5))
    local coreW = math.max(2, math.floor((2 * gui.ui.w * sw) / aW + 0.5))
    local outW = coreW + brdPx * 2
    local overPx = math.max(1, math.floor(((overArtPx or 3) * gui.ui.h * sh) / aH + 0.5))
    local cxPx = math.floor(centerX * sw + 0.5)
    local byPx = math.floor(barY * sh + 0.5)
    local bhPx = math.max(1, math.floor(barH * sh + 0.5))
    local ox = cxPx - math.floor(outW * 0.5)
    local oy = byPx - overPx
    local oh = bhPx + overPx * 2
    gui:drawRect(ox * pxW, oy * pxH, outW * pxW, oh * pxH, RH_UITheme.FILL.tickBrd)
    gui:drawRect((ox + brdPx) * pxW, (oy + brdPx) * pxH, coreW * pxW, (oh - brdPx * 2) * pxH, fillCol)
end

function RH_UIWidgets.oemRect(gui, x, y, w, h, artW, artH)
    local ui = gui.ui
    local aW = artW or 802
    local aH = artH or 640
    local sw = g_screenWidth or 1920
    local sh = g_screenHeight or 1080
    local bx = math.floor(ui.x * sw + 0.5) / sw
    local topY = math.floor((ui.y + ui.h) * sh + 0.5) / sh
    local rx = math.floor((bx + (x / aW) * ui.w) * sw + 0.5) / sw
    local ry = math.floor((topY - ((y + h) / aH) * ui.h) * sh + 0.5) / sh
    local rw = math.max(1 / sw, math.floor(((w / aW) * ui.w) * sw + 0.5) / sw)
    local rh = math.max(1 / sh, math.floor(((h / aH) * ui.h) * sh + 0.5) / sh)
    return rx, ry, rw, rh
end

function RH_UIWidgets.drawDivider(gui, x, y, w, artW, artH)
    local lx, ly, lw, lh = RH_UIWidgets.oemRect(gui, x, y, w, 2, artW, artH)
    if gui.uiUVs and gui.uiUVs["category_line"] then
        gui:drawUITexture("category_line", lx, ly, lw, lh, RH_UITheme.FILL.white)
    else
        local sx, sy, sw, sh = RH_UIWidgets.oemRect(gui, x, y, w, 1, artW, artH)
        gui:drawRect(sx, sy, sw, sh, RH_UITheme.FILL.divider)
    end
end

function RH_UIWidgets.drawDockSnapPlaceholder(gui, dockX, dockY, dockW, dockH)
    local screenW = g_screenWidth or 1920
    local screenH = g_screenHeight or 1080
    local snapX = math.floor(dockX * screenW + 0.5) / screenW
    local snapY = math.floor(dockY * screenH + 0.5) / screenH
    local snapW = math.floor(dockW * screenW + 0.5) / screenW
    local snapH = math.floor(dockH * screenH + 0.5) / screenH

    gui:drawRoundedBox(snapX, snapY, snapW, snapH, RH_UITheme.DOCK_FILL, RH_UITheme.DOCK_BORDER, 6, 2)

    local lbl = RH_UIWidgets.tr("rhm_ui_snap_dock", "SNAP TO DOCK")
    setTextAlignment(RenderText.ALIGN_CENTER)
    setTextBold(true)
    local col = RH_UITheme.TXT.limeBright
    setTextColor(col[1], col[2], col[3], 0.95)
    renderText(snapX + snapW * 0.5, snapY + snapH * 0.5 - 0.006, 0.015, lbl)
    RH_UIWidgets.resetTextState()
end

function RH_UIWidgets.checkHover(mouseX, mouseY, x, y, w, h)
    local mx, my = mouseX, mouseY
    if (not mx or not my or (mx == 0 and my == 0)) and g_lastMousePosX and g_lastMousePosY then
        mx, my = g_lastMousePosX, g_lastMousePosY
    end
    if not mx or not my then return false end
    return mx >= x and mx <= x + w and my >= y and my <= y + h
end
