-- EN: Rigid 3D scenegraph 7-segment LCD display and screw-down lid kinematics for handheld probes.
--     Extracted from RH_HandToolMoistureMeter to keep HandTool specialization focused on lifecycle/input.
-- UA: Керування 3D-LCD (7-сегментні меші) та кінематика гвинтової кришки для ручних щупів вологості.
--     Винесено з RH_HandToolMoistureMeter, щоб спеціалізація відповідала лише за цикл та ввід.

RH_ProbeLcd3D = {}

-- Standard 7-segment truth tables: a(1), b(2), c(3), d(4), e(5), f(6), g(7)
local SEG_PATTERNS = {
    [0]  = { true,  true,  true,  true,  true,  true,  false },
    [1]  = { false, true,  true,  false, false, false, false },
    [2]  = { true,  true,  false, true,  true,  false, true  },
    [3]  = { true,  true,  true,  true,  false, false, true  },
    [4]  = { false, true,  true,  false, false, true,  true  },
    [5]  = { true,  false, true,  true,  false, true,  true  },
    [6]  = { true,  false, true,  true,  true,  true,  true  },
    [7]  = { true,  true,  true,  false, false, false, false },
    [8]  = { true,  true,  true,  true,  true,  true,  true  },
    [9]  = { true,  true,  true,  true,  false, true,  true  },
    [-1] = { false, false, false, false, false, false, true  }, -- '-'
    [-2] = { false, false, false, false, false, false, false }, -- blank
}

-- 6-frame perimeter chase for active scan feedback
local SCAN_CHASE = {
    { true,  false, false, false, false, false, false },
    { false, true,  false, false, false, false, false },
    { false, false, true,  false, false, false, false },
    { false, false, false, true,  false, false, false },
    { false, false, false, false, true,  false, false },
    { false, false, false, false, false, true,  false },
}

local function applyDigitPattern(segNodes, pattern)
    if segNodes == nil then return end
    for i = 1, 7 do
        local node = segNodes[i]
        if node ~= nil and entityExists(node) then
            setVisibility(node, pattern[i] == true)
        end
    end
end

---EN: Resolves rigid 3D liquid-crystal mesh display child nodes (zero-allocation scenegraph control)
function RH_ProbeLcd3D.initLcdNodes(lcdNode)
    local l3 = {
        digits = { {}, {}, {} },
        dot = nil,
        pct = nil,
        bars = {},
        status = {},
        lastKey = "",
    }
    if lcdNode ~= nil and entityExists(lcdNode) and getNumOfChildren(lcdNode) >= 7 then
        for dIdx = 1, 3 do
            local dGrp = getChildAt(lcdNode, dIdx - 1)
            if dGrp ~= nil and dGrp ~= 0 and getNumOfChildren(dGrp) >= 7 then
                for sIdx = 1, 7 do
                    l3.digits[dIdx][sIdx] = getChildAt(dGrp, sIdx - 1)
                end
            end
        end
        l3.dot = getChildAt(lcdNode, 3)
        l3.pct = getChildAt(lcdNode, 4)
        local bGrp = getChildAt(lcdNode, 5)
        if bGrp ~= nil and bGrp ~= 0 then
            local nb = math.min(8, getNumOfChildren(bGrp))
            for i = 1, nb do
                l3.bars[i] = getChildAt(bGrp, i - 1)
            end
        end
        local sGrp = getChildAt(lcdNode, 6)
        if sGrp ~= nil and sGrp ~= 0 then
            local ns = math.min(4, getNumOfChildren(sGrp))
            for i = 1, ns do
                l3.status[i] = getChildAt(sGrp, i - 1)
            end
        end
    end
    return l3
end

---EN: Screw-down grinding lid kinematics (t: 0.0 = open poised, 1.0 = screwed tight)
function RH_ProbeLcd3D.updateLidPose(spec, t)
    if spec.lidNode == nil or not entityExists(spec.lidNode) then
        return
    end
    local p = math.max(0.0, math.min(1.0, t or 0.0))
    local engageZ = spec.lidClosedZ + 0.022 -- top of threaded chrome spindle

    if p <= 0.25 then
        -- Stage 1 (0..25%): Glide smoothly from open side pose onto top of center spindle
        local s = p / 0.25
        s = s * s * (3.0 - 2.0 * s) -- smoothstep
        local lx = spec.lidOpenX + (spec.lidClosedX - spec.lidOpenX) * s
        local ly = spec.lidOpenY + (spec.lidClosedY - spec.lidOpenY) * s
        local lz = spec.lidOpenZ + (engageZ - spec.lidOpenZ) * s
        local rx = spec.lidOpenRx * (1.0 - s)
        local ry = spec.lidOpenRy * (1.0 - s)
        local rz = spec.lidOpenRz * (1.0 - s)
        setTranslation(spec.lidNode, lx, ly, lz)
        setRotation(spec.lidNode, rx, ry, rz)
    else
        -- Stage 2 (25..100%): Spin 2 full clockwise rotations (720 deg) while threading down onto chamber
        local s = (p - 0.25) / 0.75
        local smoothS = s * s * (3.0 - 2.0 * s)
        local lz = engageZ + (spec.lidClosedZ - engageZ) * smoothS
        local spinAngle = -math.pi * 4.0 * smoothS -- 2 full clockwise turns around +Z spindle
        setTranslation(spec.lidNode, spec.lidClosedX, spec.lidClosedY, lz)
        setRotation(spec.lidNode, 0.0, 0.0, spinAngle)
    end
end

---EN: Updates 3D LCD 7-segment digits, progress bars, and status LEDs (zero allocations)
function RH_ProbeLcd3D.update(spec)
    local l3 = spec and spec.lcd3d
    if l3 == nil or l3.digits[1][1] == nil then
        return
    end

    local d0, d1, d2 = -1, -1, -1
    local showDot = true
    local showPct = true
    local barCount = 0
    local statusIdx = 0

    if spec.isScanning then
        local elapsed = spec.scanElapsedMs or 0
        local prog = math.max(0.0, math.min(1.0, elapsed / math.max(1, spec.scanDurationMs)))
        local scanFrame = (math.floor(elapsed / 120) % 6) + 1
        barCount = math.max(1, math.min(8, math.floor(prog * 8.0 + 0.99)))
        showDot = false
        showPct = false
        local key = string.format("S:%d:%d", scanFrame, barCount)
        if l3.lastKey == key then
            return
        end
        l3.lastKey = key

        applyDigitPattern(l3.digits[1], SCAN_CHASE[scanFrame])
        applyDigitPattern(l3.digits[2], SCAN_CHASE[((scanFrame + 1) % 6) + 1])
        applyDigitPattern(l3.digits[3], SCAN_CHASE[((scanFrame + 3) % 6) + 1])
    elseif spec.hasReading then
        local r = spec.reading
        if r.valid then
            local tenthsTotal = math.floor(math.max(0.0, math.min(99.9, r.primaryPct)) * 10.0 + 0.5)
            local tens = math.floor(tenthsTotal / 100)
            local ones = math.floor((tenthsTotal % 100) / 10)
            local tenths = tenthsTotal % 10
            d0 = (tens > 0) and tens or -2
            d1 = ones
            d2 = tenths
            showDot = true
            showPct = true

            local readingIsSoil = (r.mode == "soil")
            local minScale, maxScale = 5.0, 32.0
            if r.limitPct > 45.0 then
                minScale, maxScale = 30.0, 88.0
            elseif readingIsSoil or r.limitPct > 25.0 then
                minScale, maxScale = 10.0, 48.0
            end
            local frac = math.max(0.0, math.min(1.0, (r.primaryPct - minScale) / (maxScale - minScale)))
            barCount = math.max(1, math.min(8, math.floor(frac * 8.0 + 0.5)))

            if readingIsSoil then
                if r.severity == 4 or r.severity == 3 then
                    statusIdx = 4 -- FROZEN / MUD
                elseif r.severity == 2 then
                    statusIdx = 3 -- STKY
                elseif r.soilState == "dry" then
                    statusIdx = 1 -- DRY
                else
                    statusIdx = 2 -- OPT
                end
            else
                if (r.minDryPct or 0) > 0 and r.primaryPct < r.minDryPct then
                    statusIdx = 1 -- DRY (over-dry grain)
                elseif r.severity == 3 then
                    statusIdx = 4 -- WET
                elseif r.severity >= 1 then
                    statusIdx = 3 -- DAMP
                elseif r.primaryPct < (r.limitPct - 2.0) then
                    statusIdx = 1 -- DRY
                else
                    statusIdx = 2 -- OPT
                end
            end
        else
            d0, d1, d2 = -1, -1, -1
            showDot = false
            showPct = false
        end

        local key = string.format("R:%d:%d:%d:%d:%d:%d", d0, d1, d2, showDot and 1 or 0, barCount, statusIdx)
        if l3.lastKey == key then
            return
        end
        l3.lastKey = key

        applyDigitPattern(l3.digits[1], SEG_PATTERNS[d0] or SEG_PATTERNS[-1])
        applyDigitPattern(l3.digits[2], SEG_PATTERNS[d1] or SEG_PATTERNS[-1])
        applyDigitPattern(l3.digits[3], SEG_PATTERNS[d2] or SEG_PATTERNS[-1])
    else
        local key = "IDLE"
        if l3.lastKey == key then
            return
        end
        l3.lastKey = key
        applyDigitPattern(l3.digits[1], SEG_PATTERNS[-1])
        applyDigitPattern(l3.digits[2], SEG_PATTERNS[-1])
        applyDigitPattern(l3.digits[3], SEG_PATTERNS[-1])
        showDot = true
        showPct = true
        barCount = 0
        statusIdx = 0
    end

    if l3.dot ~= nil and entityExists(l3.dot) then
        setVisibility(l3.dot, showDot)
    end
    if l3.pct ~= nil and entityExists(l3.pct) then
        setVisibility(l3.pct, showPct)
    end
    for i = 1, 8 do
        local bn = l3.bars[i]
        if bn ~= nil and entityExists(bn) then
            setVisibility(bn, i <= barCount)
        end
    end
    for i = 1, 4 do
        local sn = l3.status[i]
        if sn ~= nil and entityExists(sn) then
            setVisibility(sn, i == statusIdx)
        end
    end
end
