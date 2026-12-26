-- EN: Physics-based engine load and speed limit calculator for combine harvesters.
--     Tracks cut area and harvested mass each tick to compute: engine load (%),
--     dynamic speed limit, productivity (t/h, L/h), yield (t/ha), and crop loss (%)
--     from combine settings deviation. Supports grain, forage, root, and cotton types.
-- UA: Фізичний калькулятор навантаження двигуна та ліміту швидкості для комбайнів.
--     Відстежує площу зрізу та масу врожаю кожен тік для розрахунку: навантаження (%),
--     динамічного ліміту швидкості, продуктивності (т/год, л/год), врожайності (т/га)
--     та втрат врожаю (%) від відхилення налаштувань. Підтримує зернові, форажні, коренеплоди, бавовну.
RHM_LoadCalculator = {}
local LoadCalculator_mt = Class(RHM_LoadCalculator)


function RHM_LoadCalculator.new(modDirectory)
    local self = setmetatable({}, LoadCalculator_mt)

    self.modDirectory = modDirectory or g_currentModDirectory

    -- EN: average load calculation data / UA: Дані для розрахунку середнього навантаження
    self.totalDistance = 0
    self.totalArea = 0
    self.currentTime = 0
    self.avgTime = 800  -- EN: 800ms between measuring / UA: 800мс між вимірами
    self.distanceForMeasuring = 2.0  -- EN: 2.0 meters / UA: 2.0 метри

    -- EN: Base perf (will be set in onLoad) / UA: Базова продуктивність (оновиться в onLoad)
    self.basePerfMass = 0  -- EN: kg per second / UA: кг на секунду
    self.currentAvgMass = 0
    self.lastAvgMass = 0  -- EN: Prior average for acceleration / UA: Попереднє середнє для прискорення
    self.rawAvgMass = 0  -- EN: Raw unsmoothed value for braking / UA: Сире незгладжене для гальмування

    -- EN: Current Load Enum / UA: Поточне навантаження
    self.engineLoad = 0
    self.speedLimit = 5.5  -- EN: Initial approach km/h limit / UA: Початковий ліміт швидкості входу
    self.genuineSpeedLimit = -1  -- EN: Genuine limits from game db / UA: Ліміт з гри
    self.lastCropType = nil  -- EN: Last crop / UA: Остання культура
    self.lastHarvestTime = 0  -- EN: Last harvest time / UA: Час останнього збирання

    -- Crop loss and productivity
    self.cropLoss = 0  -- EN: Current crop loss (%) / UA: Поточні втрати врожаю (%)
    self.cutterWearLoss = 0   -- EN: Loss from cutterbar knife wear (%) / UA: Втрати від зносу жатки (%)
    self.combineWearLoss = 0  -- EN: Loss from thresher wear (%) / UA: Втрати від зносу комбайна (%)
    self.totalWearLoss = 0    -- EN: Total mechanical wear loss (%) / UA: Сумарні втрати від зносу (%)
    self.lastCutterDamage = 0 -- EN: Cached cutter damage (0..1) / UA: Кешований знос жатки
    self.lastCombineDamage = 0 -- EN: Cached combine damage (0..1) / UA: Кешований знос комбайна
    self.currentMoisture = 0
    self.currentMoistureLimit = 14.5
    self.currentMoistureMode = "grain"
    self.currentStrawWetnessRatio = 0
    self.currentSoilMoisturePct = 18.0
    self.currentSoilWetnessRatio = 0
    self.currentSoilState = "optimal"
    self.currentMoistureSource = "rhm"
    self.lastStrawHeaderMult = 1.0
    self.lastStrawChopperMult = 1.0
    self.tonPerHour = 0  -- EN: Yield in T/h / UA: Продуктивність в Т/год
    self.litersPerHour = 0  -- EN: Yield in L/h / UA: Продуктивність в Л/год
    self.hectaresPerHour = 0 -- EN: Area rate in ha/h / UA: Продуктивність в га/год
    self.totalOutputMass = 0  -- EN: Total harvested mass / UA: Загальна маса зібраного врожаю
    self.currentYield = 0     -- EN: Real-time smoothed yield (t/ha) / UA: Поточна згладжена врожайність
    self.lastValidYield = 0   -- EN: Last valid non-zero harvesting yield (t/ha) / UA: Остання валідна врожайність

    -- EN: Yield counters accumulation / UA: Накопичення продуктивності
    self.productivityMass = 0  -- EN: Accumulated mass (kg) / UA: Накопичена маса (кг)
    self.productivityLiters = 0  -- EN: Accumulated volume (L) / UA: Накопичений об'єм (л)
    self.productivityTime = 0  -- EN: Accumulation time (ms) / UA: Час накопичення (мс)
    self.productivityUpdateInterval = 3000  -- EN: Update interval (ms) / UA: Інтервал оновлення

    -- EN: Load accumulator / UA: Накопичувач навантаження
    self.loadAccumulatedMass = 0 -- kg
    self.harvestActiveTime = 0   -- EN: Duration of active harvesting (ms) / UA: Тривалість активного косіння (мс)
    self.underloadTimer = 0      -- EN: Sustained underload confirmation timer (ms) / UA: Таймер підтвердження низького навантаження
    self.idleHarvestTime = 0     -- EN: Time without crop flow (ms) / UA: Час без потоку культури
    self.lastUpdateInterval = 300
    self.cropPowerSlope = 0      -- EN: Rolling crop processing power slope (HP per km/h) / UA: Ковзний нахил потужності обмолоту
    self.steadyFieldMass = 0     -- EN: Rolling baseline field crop intake (kg/s) / UA: Базова продуктивність маси на полі

    -- Combine RHMSettings System
    self.combineMemory = nil  -- EN: Will be set by rhm_Combine / UA: Буде встановлено з rhm_Combine
    self.threshingType = "grain" -- EN: Threshing system type (grain, forage, root, specialty) / UA: Тип молотильної системи
    self.currentCrop = nil    -- EN: Current crop for loss calc / UA: Поточна культура для розрахунку втрат
    self.lastHarvestingSpeed = nil -- EN: Remembered stable harvesting speed / UA: Запам'ятована швидкість збирання
    self.cropHarvestingSpeeds = {} -- EN: Per-crop remembered harvesting speeds / UA: Запам'ятовані швидкості по культурах
    self.cropObservedYields = {}   -- EN: Per-crop observed field yields (t/ha) / UA: Спостережені врожайності по культурах (т/га)
    self.lastRawLoadRatio = 0
    self.lastPowerCropRaw = 0
    self.lastRawTotalLoad = 0
    self.engineLoadRate = 0
    self._lastLookLogTime = -99999
    self._lookAheadClearTime = 0
    self._lookAheadSeenCrop = false
    self._driftPhase = math.random() * 6.283185
    self.lastAntiSlugActive = false
    self.lastAntiSlugReliefPct = 0
    self.isActivelyHarvesting = false
    self.smoothedSlopeAngle = 0
    self.smoothedBodyRollDeg = 0
    self.smoothedBodyPitchDeg = 0
    self.smoothedTerrainSlopeDeg = 0
    self.isSlopeLevelingActive = false
    self.hasSlopeCompensation = false
    self.slopeBodySource = "root"
    self._slopeBodyNode = nil
    self._slopeBodyVehicle = nil
    self._slopeBodyMachineType = nil
    self._slopeUpX = 0
    self._slopeUpY = 1
    self._slopeUpZ = 0
    self._slopeInitialized = false
    self.isStrawChopperActive = false -- EN: Whether straw chopper is actively engaging straw / UA: Чи активний подрібнювач соломи
    self.lastPowerChopper = 0     -- EN: Current straw chopper power consumption (HP) / UA: Споживання подрібнювача (к.с.)
    self.lastPowerForageFeed = 0   -- EN: Forage harvester feed rolls power (HP) / UA: Потужність живильних вальців (к.с.)
    self.lastPowerForageDrum = 0   -- EN: Forage cutterhead drum power (HP) / UA: Потужність подрібнювального барабана (к.с.)
    self.lastPowerForageBlower = 0 -- EN: Forage discharge accelerator power (HP) / UA: Потужність прискорювача викиду (к.с.)
    self.lastPowerUnload = 0       -- EN: Unloading auger/conveyor power draw (HP) / UA: Потужність шнека/транспортера вивантаження (к.с.)
    self.smoothedUnloadPowerHp = 0 -- EN: Clutch-smoothed unloading power draw (HP) / UA: Згладжена потужність вивантаження (к.с.)
    self.tailingsRatio = 0.0       -- EN: Smoothed tailings return elevator load (0..100%) / UA: Завантаження колосового елеватора дообмолоту
    self.impurityPct = 0.0         -- EN: Smoothed tank impurity/trash/dirt/leaves (%) / UA: Сміттєва домішка/земля/листя (%)
    self.crackedPct = 0.0          -- EN: Smoothed cracked/bruised/damaged crop (%) / UA: Бите/пошкоджене зерно (%)
    self.grainGrade = 0            -- EN: Current quality grade (0=N/A, 1..4) / UA: Поточний клас якості (0=Н/Д, 1..4)
    self.hasQualitySupport = false -- EN: True for grain, root, grape, olive / UA: True для зернових, коренеплодів, винограду й оливок

    -- EN: Pre-allocated circular ring buffers for rolling metrics (zero runtime table allocations)
    -- UA: Попередньо виділені кільцеві буфери для ковзних метрик (без виділення пам'яті в рантаймі)
    local PROD_RING_SIZE = 180
    self.prodRingSize = PROD_RING_SIZE
    self.prodRingMass = {}
    self.prodRingLiters = {}
    self.prodRingTime = {}
    self.prodRingArea = {}
    for i = 1, PROD_RING_SIZE do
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

    local YIELD_RING_SIZE = 180
    self.yieldRingSize = YIELD_RING_SIZE
    self.yieldRingMass = {}
    self.yieldRingArea = {}
    for i = 1, YIELD_RING_SIZE do
        self.yieldRingMass[i] = 0
        self.yieldRingArea[i] = 0
    end
    self.yieldRingHead = 1
    self.yieldSumMass = 0
    self.yieldSumArea = 0

    -- EN: Governor & entry-peak diagnostic telemetry (pre-allocated circular trace, zero hot-loop table allocations)
    -- UA: Телеметрія регулятора та детектор піку заходу (попередньо виділений буфер без алокацій у гарячому циклі)
    self.lastGovAction = "IDLE"
    self.lastLookAheadStatus = "OFF"
    self.lastLookAheadCrop = "--"
    self.entryStartSpeed = 0
    self.entryPeakLoadPct = 0
    self.entryPeakTimeSec = 0
    self._inCropPass = false
    self._traceBrakeLogged = false
    self._tracePeakLogged = false
    self._tracePeakLoggedVal = 0
    self._traceSettledLogged = false
    self._lastLookLogged = false
    self.govTraceSize = 6
    self.govTrace = {}
    for i = 1, self.govTraceSize do
        self.govTrace[i] = ""
    end
    self.govTraceHead = 0
    self.govTraceCount = 0

    rhm_log("RHM [RHM_LoadCalculator]: RHM: RHM_LoadCalculator initialized")

    return self
end

---EN: Resolves engine horsepower (HP) from vehicle motorized spec, configuration, or carrier tractor (NEXAT/towed).
---UA: Визначає потужність двигуна (к.с.) зі специфікації, конфігурації техніки або тягового трактора (NEXAT/причіпні).

function RHM_LoadCalculator:reset()
    self.totalDistance = 0
    self.totalArea = 0
    self.currentTime = 0
    self.loadAccumulatedMass = 0
    self.currentAvgMass = 0
    self.rawAvgMass = 0
    self.smoothedSpeed = nil
    self.engineLoad = 0
    self.cropLoss = 0
    self.cutterWearLoss = 0
    self.combineWearLoss = 0
    self.totalWearLoss = 0
    self.wearLoss = 0
    self.aiBrakeFactor = 1.0
    self.aiLossClearTimer = 0
    local fullLimit = (self.genuineSpeedLimit and self.genuineSpeedLimit > 0 and self.genuineSpeedLimit)
        or (self.vanillaWorkingSpeed and self.vanillaWorkingSpeed > 0 and self.vanillaWorkingSpeed)
        or 10.0
    if self.vanillaWorkingSpeed and self.vanillaWorkingSpeed < fullLimit then
        fullLimit = self.vanillaWorkingSpeed
    end
    self.speedLimit = fullLimit
    -- NOTE: self.lastHarvestingSpeed and self.cropHarvestingSpeeds are intentionally PRESERVED across headland turns!
    self.productivityMass = 0
    self.productivityLiters = 0
    self.productivityTime = 0
    self.tonPerHour = 0
    self.litersPerHour = 0
    self.hectaresPerHour = 0

    self.prodRingHead = 1
    self.prodSumMass = 0
    self.prodSumLiters = 0
    self.prodSumTime = 0
    self.prodSumArea = 0
    if self.prodRingMass then
        for i = 1, (self.prodRingSize or 180) do
            self.prodRingMass[i] = 0
            self.prodRingLiters[i] = 0
            self.prodRingTime[i] = 0
            self.prodRingArea[i] = 0
        end
    end

    self.yieldRingHead = 1
    self.yieldSumMass = 0
    self.yieldSumArea = 0
    if self.yieldRingMass then
        for i = 1, (self.yieldRingSize or 180) do
            self.yieldRingMass[i] = 0
            self.yieldRingArea[i] = 0
        end
    end

    self.currentYield = 0
    self.instantYield = 0
    self.harvestActiveTime = 0
    self.underloadTimer = 0
    self.idleHarvestTime = 0
    self.cropPowerSlope = 0
    self.steadyFieldMass = 0
    self.isStrawChopperActive = false
    self.lastPowerBase = 0
    self.lastPowerHeader = 0
    self.lastPowerProcess = 0
    self.lastPowerProcessClean = 0
    self.lastPowerSoil = 0
    self.lastPowerUnload = 0
    self.lastPowerTotal = 0
    self.tailingsRatio = 0.0
    self.sepLossPct = 0.0
    self.clnLossPct = 0.0
    self.sieveSpeedBonus = 0.0
    self.impurityPct = 0.0
    self.crackedPct = 0.0
    self.grainGrade = 0
    self.lastPowerChopper = 0
    self.lastPowerForageFeed = 0
    self.lastPowerForageDrum = 0
    self.lastPowerForageBlower = 0
    self.baseLoss = 0
    self.settingsLoss = 0
    self.moistureLoss = 0
    self.slopeLoss = 0
    self.lastWeedHeaderMult = 1.0
    self.lastWeedDrumMult = 1.0
    self.lastClogDragMult = 1.0
    self.lastWetSoilMult = 1.0
    self.lastMoistureFactor = 1.0
    self.lastRotorOverRevMult = 1.0
    self.lastClogLossPct = 0
    self.lastVEquilibrium = 0
    self.lastVPredicted = 0
    self._lookAheadVPred = nil
    self._lookAheadHasCrop = false
    self._lookAheadClearTime = 0
    self._lookAheadSeenCrop = false
    self.lastGovAction = "IDLE"
    self.lastLookAheadStatus = "OFF"
    self.lastLookAheadCrop = "--"
    self.lastRawLoadRatio = 0
    self.lastPowerCropRaw = 0
    self.lastRawTotalLoad = 0
    self.engineLoadRate = 0
    self._inCropPass = false
    self._lastLookLogged = false
end

---EN: Calculates engine load based crop losses / UA: Розраховує втрати врожаю від перевантаження
