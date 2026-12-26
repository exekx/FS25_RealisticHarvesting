-- ============================================================================
-- RH_UIColors.lua
-- Realistic Harvesting Mod - Unified UI Color Palette Database
-- ============================================================================
-- Technical architecture:
--   Centralized, deterministic color repository matching native GIANTS Engine 10
--   FS25 design system ($preset_fs25_colorMainHighlight, $preset_fs25_colorOrangeDark, etc.).
--   Guarantees vivid, high-contrast, authentic in-game colors across full-screen
--   telematics and analytical dashboards, eliminating muted / washed-out tones.
-- ============================================================================

RH_UIColors = {}

-- ----------------------------------------------------------------------------
-- 1. BASE COLOR PALETTE (FS25 Vibrant Native Equivalents)
-- ----------------------------------------------------------------------------
-- Vibrant Lime Highlight (matching $preset_fs25_colorMainHighlight / native UI neon)
RH_UIColors.GREEN = { 0.61, 0.85, 0.15, 1.0 }

-- Bright Vibrant Yellow (Grade B, intermediate warning, active in-progress status)
RH_UIColors.YELLOW = { 0.95, 0.85, 0.12, 1.0 }

-- Intense Warm Orange (Grade C, elevated loss warning, heavy wear)
RH_UIColors.ORANGE = { 0.98, 0.52, 0.10, 1.0 }

-- Vivid Alert Red (Grade D/F, critical losses, financial debit, engine overload)
RH_UIColors.RED = { 0.96, 0.22, 0.20, 1.0 }

-- Crisp Pure White (Primary text, zero-loss baseline, neutral idle metrics)
RH_UIColors.WHITE = { 1.00, 1.00, 1.00, 1.0 }

-- Muted Gray (Secondary labels, inactive / off states, disabled metrics)
RH_UIColors.GRAY = { 0.65, 0.68, 0.72, 1.0 }

-- Vivid Cyan (Informational indicators, telemetry accents)
RH_UIColors.CYAN = { 0.20, 0.75, 0.95, 1.0 }

-- Semantic Aliases
RH_UIColors.PROFIT   = RH_UIColors.GREEN
RH_UIColors.LOSS     = RH_UIColors.RED
RH_UIColors.WARN     = RH_UIColors.ORANGE
RH_UIColors.NEUTRAL  = RH_UIColors.WHITE
RH_UIColors.DIM      = RH_UIColors.GRAY
RH_UIColors.ALERT    = RH_UIColors.RED

-- Grade Aliases
RH_UIColors.RANK_S = RH_UIColors.GREEN
RH_UIColors.RANK_A = RH_UIColors.GREEN
RH_UIColors.RANK_B = RH_UIColors.YELLOW
RH_UIColors.RANK_C = RH_UIColors.ORANGE
RH_UIColors.RANK_D = RH_UIColors.RED
RH_UIColors.RANK_F = RH_UIColors.RED

-- ----------------------------------------------------------------------------
-- 2. HELPER UTILITIES
-- ----------------------------------------------------------------------------

---Apply color to a GuiElement text
function RH_UIColors.applyTextColor(element, color)
    if element and element.setTextColor and color then
        element:setTextColor(color[1], color[2], color[3], color[4] or 1.0)
    end
end

---Apply color to a GuiElement image / overlay
function RH_UIColors.applyImageColor(element, color)
    if element and element.setImageColor and color then
        element:setImageColor(nil, color[1], color[2], color[3], color[4] or 1.0)
    end
end

---Get semantic color for crop loss percentage
function RH_UIColors.getLossColor(lossPct)
    if not lossPct or lossPct <= 0 then
        return RH_UIColors.WHITE
    elseif lossPct < 1.50 then
        return RH_UIColors.GREEN
    elseif lossPct < 3.00 then
        return RH_UIColors.ORANGE
    else
        return RH_UIColors.RED
    end
end

---Get semantic color for financial net margin or balance
function RH_UIColors.getMoneyColor(rawMoney)
    if not rawMoney or rawMoney == 0 then
        return RH_UIColors.WHITE
    elseif rawMoney > 0 then
        return RH_UIColors.GREEN
    else
        return RH_UIColors.RED
    end
end

---Get semantic color for efficiency letter grade
function RH_UIColors.getRankColor(rank)
    local clean = tostring(rank or "A"):gsub("%[", ""):gsub("%]", ""):upper()
    if clean == "S" or clean == "A" then
        return RH_UIColors.GREEN
    elseif clean == "B" then
        return RH_UIColors.YELLOW
    elseif clean == "C" then
        return RH_UIColors.ORANGE
    else
        return RH_UIColors.RED
    end
end

---Get semantic color for mechanical wear / damage ratio
function RH_UIColors.getWearColor(damageRatio)
    local dmg = damageRatio or 0
    if dmg <= 0 then
        return RH_UIColors.WHITE
    elseif dmg < 0.25 then
        return RH_UIColors.GREEN
    elseif dmg < 0.50 then
        return RH_UIColors.ORANGE
    else
        return RH_UIColors.RED
    end
end

---Get semantic color for engine power load ratio
function RH_UIColors.getLoadColor(loadRatio)
    local l = loadRatio or 0
    if l <= 0 or l < 0.35 then
        return RH_UIColors.WHITE
    elseif l <= 0.80 then
        return RH_UIColors.GREEN
    elseif l <= 0.95 then
        return RH_UIColors.ORANGE
    else
        return RH_UIColors.RED
    end
end

---Get semantic color for field or operation status code
function RH_UIColors.getStatusColor(statusCode)
    if not statusCode or statusCode == "" or statusCode == "--" then
        return RH_UIColors.GRAY
    end
    local code = tostring(statusCode):upper()
    if code == "HARVESTING" or code == "COMPLETED" or code == "DONE" then
        return RH_UIColors.GREEN
    elseif code == "IN_PROGRESS" or code == "TRANSIT" or code == "IDLE" or code == "OCCUPIED" then
        return RH_UIColors.YELLOW
    elseif code == "READY" then
        return RH_UIColors.ORANGE
    elseif code == "GROWING" or code == "CONTRACT" then
        return RH_UIColors.CYAN
    elseif code == "WITHERED" then
        return RH_UIColors.RED
    elseif code == "BARE" or code == "ENDED" or code == "SOLD" or code == "PARKED" or code == "DECOMMISSIONED" then
        return RH_UIColors.GRAY
    else
        return RH_UIColors.WHITE
    end
end
