-- EN: Zero-allocation O(1) circular ring buffers for rolling throughput (t/h, L/h, ha/h) and yield (t/ha).
-- UA: Кільцеві буфери O(1) без алокацій для ковзної продуктивності (т/год, л/год, га/год) та врожайності (т/га).

RH_ProductivityMeter = {}

function RHM_LoadCalculator:getTonPerHour()
    return self.tonPerHour
end

---EN: Returns yield in L/h / UA: Розрахунок літрів на годину
function RHM_LoadCalculator:getLitersPerHour()
    return self.litersPerHour or 0
end

---EN: Returns calculated area rate in hectares per hour / UA: Повертає продуктивність у гектарах на годину
function RHM_LoadCalculator:getHectaresPerHour()
    return self.hectaresPerHour or 0
end

---EN: Updates sliding window rolling averages for metric evaluations (O(1) circular ring buffer)
---UA: Оновлює ковзні середні продуктивності (O(1) кільцевий буфер без виділення пам'яті)
function RHM_LoadCalculator:updateProductivity(mass, liters, dt, area)
    self.totalOutputMass = self.totalOutputMass + (mass or 0)

    if not self.prodRingMass then
        self.prodRingSize = 180
        self.prodRingMass = {}
        self.prodRingLiters = {}
        self.prodRingTime = {}
        self.prodRingArea = {}
        for i = 1, self.prodRingSize do
            self.prodRingMass[i] = 0
            self.prodRingLiters[i] = 0
            self.prodRingTime[i] = 0
            self.prodRingArea[i] = 0
        end
        self.prodRingHead = 1
        self.prodSumMass = 0
        self.prodSumLiters = 0
        self.prodSumTime = 0
        self.prodSumArea = 0
    end

    local head = self.prodRingHead
    local oldM = self.prodRingMass[head]
    local oldL = self.prodRingLiters[head]
    local oldT = self.prodRingTime[head]
    local oldA = self.prodRingArea[head]

    local m = mass or 0
    local l = liters or 0
    local t = dt or 0
    local a = area or 0

    self.prodSumMass = math.max(0, self.prodSumMass - oldM + m)
    self.prodSumLiters = math.max(0, self.prodSumLiters - oldL + l)
    self.prodSumTime = math.max(0, self.prodSumTime - oldT + t)
    self.prodSumArea = math.max(0, self.prodSumArea - oldA + a)

    self.prodRingMass[head] = m
    self.prodRingLiters[head] = l
    self.prodRingTime[head] = t
    self.prodRingArea[head] = a

    self.prodRingHead = (head % self.prodRingSize) + 1

    local dtSec = math.min(0.2, math.max(0.001, (dt or 16) / 1000.0))
    if self.prodSumTime > 100 and self.prodSumMass > 0.001 then
        local hours = self.prodSumTime / 3600000
        local rawTonPerHour = (self.prodSumMass / 1000) / hours
        local rawLitersPerHour = self.prodSumLiters / hours
        local rawHectaresPerHour = (self.prodSumArea / 10000) / hours

        -- Physical inertia time constant for grain separator, sieves, and elevator (tau = 1.8s)
        local tauTph = 1.8
        local blendTph = 1.0 - math.exp(-dtSec / tauTph)

        if (self.tonPerHour or 0) <= 0.01 then
            self.tonPerHour = rawTonPerHour * 0.5
        else
            self.tonPerHour = self.tonPerHour + (rawTonPerHour - self.tonPerHour) * blendTph
        end

        if (self.litersPerHour or 0) <= 0.1 then
            self.litersPerHour = rawLitersPerHour * 0.5
        else
            self.litersPerHour = self.litersPerHour + (rawLitersPerHour - self.litersPerHour) * blendTph
        end

        if (self.hectaresPerHour or 0) <= 0.001 then
            self.hectaresPerHour = rawHectaresPerHour * 0.5
        else
            self.hectaresPerHour = self.hectaresPerHour + (rawHectaresPerHour - self.hectaresPerHour) * blendTph
        end
    else
        -- Smooth fade-out between passes / headland turns
        local fadeBlend = 1.0 - math.exp(-dtSec / 0.8)
        self.tonPerHour = (self.tonPerHour or 0) * (1.0 - fadeBlend)
        self.litersPerHour = (self.litersPerHour or 0) * (1.0 - fadeBlend)
        self.hectaresPerHour = (self.hectaresPerHour or 0) * (1.0 - fadeBlend)
        if (self.tonPerHour or 0) < 0.05 then
            self.tonPerHour = 0
            self.litersPerHour = 0
            self.hectaresPerHour = 0
        end
    end
end

---EN: Processes complete physical output block calculations (O(1) running sum, zero GC allocations)
---UA: Виконує розрахунки врожайності (O(1) ковзна сума, нуль алокацій у GC)
function RHM_LoadCalculator:updateProductivityAndYield(mass, liters, area, dt)
    self:updateProductivity(mass, liters, dt, area)
    if (area or 0) <= 0.0001 and (mass or 0) <= 0.001 then
        self.currentYield = self.currentYield or 0
        return
    end

    if not self.yieldRingMass then
        self.yieldRingSize = 180
        self.yieldRingMass = {}
        self.yieldRingArea = {}
        for i = 1, self.yieldRingSize do
            self.yieldRingMass[i] = 0
            self.yieldRingArea[i] = 0
        end
        self.yieldRingHead = 1
        self.yieldSumMass = 0
        self.yieldSumArea = 0
    end

    local head = self.yieldRingHead
    local oldM = self.yieldRingMass[head]
    local oldA = self.yieldRingArea[head]

    local m = mass or 0
    local a = area or 0

    self.yieldSumMass = math.max(0, self.yieldSumMass - oldM + m)
    self.yieldSumArea = math.max(0, self.yieldSumArea - oldA + a)

    self.yieldRingMass[head] = m
    self.yieldRingArea[head] = a

    self.yieldRingHead = (head % self.yieldRingSize) + 1

    if self.yieldSumArea > 0.1 then
        local rawYield = (self.yieldSumMass / self.yieldSumArea) * 10
        local alpha = 0.03
        if not self.currentYield or self.currentYield == 0 then self.currentYield = rawYield end
        self.currentYield = self.currentYield * (1 - alpha) + rawYield * alpha
        if self.currentYield > 0.1 then
            self.lastValidYield = self.currentYield
        end
    end
end

