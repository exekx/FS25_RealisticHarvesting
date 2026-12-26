-- EN: Pure Lua 5.1 bitwise helpers compatible with GIANTS Engine 10.
--     Shared by weed density bitfield decoding and network dirtyMask checks.
-- UA: Побітові допоміжні функції для Lua 5.1, сумісні з GIANTS Engine 10.
--     Використовуються для бітових масок бур'янів та мережевих dirtyMask.

RH_BitUtil = {}

function RH_BitUtil.band(a, b)
    if bitAND ~= nil then
        return bitAND(a, b)
    elseif bit32 and bit32.band then
        return bit32.band(a, b)
    elseif bit and bit.band then
        return bit.band(a, b)
    end
    if b and b > 0 then
        return ((math.floor(a / b) % 2) == 1) and b or 0
    end
    return 0
end

function RH_BitUtil.rshift(val, count)
    if bitShiftRight ~= nil then
        return bitShiftRight(val, count)
    elseif bit32 and bit32.rshift then
        return bit32.rshift(val, count)
    elseif bit and bit.rshift then
        return bit.rshift(val, count)
    end
    return math.floor(val / (2 ^ count))
end
