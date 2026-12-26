-- EN: Weather sensor reading, solar/dew evaporation physics, simulation stepping,
--     and 24h harvest-window forecasting extracted from RHM_MoistureSystem.
-- UA: Зчитування погоди, фізика випаровування/роси, кроки симуляції та прогноз вікна збирання.

RH_MoistureWeatherSim = {}

local function clamp(v, lo, hi)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local MONTHLY_SOLAR_PARAMS = {
    [1]  = { sunrise = 8.25, sunset = 15.75, peak = 0.32 },
    [2]  = { sunrise = 7.50, sunset = 16.75, peak = 0.45 },
    [3]  = { sunrise = 6.75, sunset = 18.00, peak = 0.65 },
    [4]  = { sunrise = 6.00, sunset = 19.25, peak = 0.82 },
    [5]  = { sunrise = 5.35, sunset = 20.25, peak = 0.94 },
    [6]  = { sunrise = 5.00, sunset = 21.00, peak = 1.00 },
    [7]  = { sunrise = 5.15, sunset = 20.85, peak = 0.98 },
    [8]  = { sunrise = 5.75, sunset = 19.90, peak = 0.88 },
    [9]  = { sunrise = 6.50, sunset = 18.75, peak = 0.72 },
    [10] = { sunrise = 7.25, sunset = 17.25, peak = 0.52 },
    [11] = { sunrise = 7.85, sunset = 16.00, peak = 0.36 },
    [12] = { sunrise = 8.35, sunset = 15.50, peak = 0.28 },
}


local function getCurrentGameMinutes()
    local env = g_currentMission and g_currentMission.environment
    if not env then
        return 720.0
    end
    local day = env.currentMonotonicDay or env.currentDay or 1
    local dayTimeMs = env.dayTime or (12 * 3600000)
    return ((day - 1) * 1440.0) + (dayTimeMs / 60000.0)
end

local function getCurrentHour()
    local env = g_currentMission and g_currentMission.environment
    if not env then
        return 12.0
    end
    if type(env.dayTime) == "number" then
        return (env.dayTime / 3600000.0) % 24.0
    end
    return ((env.currentHour or 12) + ((env.currentMinute or 0) / 60.0)) % 24.0
end

local function getCurrentMonth()
    local env = g_currentMission and g_currentMission.environment
    local period = (env and (env.currentPeriod or env.currentVisualPeriod)) or 6
    -- In FS25 period 1 = March -> month 3
    local m = period + 2
    if m > 12 then
        m = m - 12
    end
    return m
end

local function getMultiDayTimeScale()
    local env = g_currentMission and g_currentMission.environment
    local daysPerPeriod = (env and env.daysPerPeriod) or 1
    local clamped = math.max(1, math.min(5, daysPerPeriod))
    return 1.0 / math.sqrt(clamped)
end

---EN: Returns true when native FS25 Weather has been synced and has forecast entries safe to query.
---UA: Повертає true, коли нативний Weather у FS25 синхронізований та має прогноз, безпечний для опитування.
---@param weather table|nil
---@return boolean
function RHM_MoistureSystem.isNativeWeatherReady(weather)
    local env = g_currentMission and g_currentMission.environment
    weather = weather or (env and env.weather)
    if weather == nil then
        return false
    end
    local mission = g_currentMission
    local isServer = (mission and mission.getIsServer and mission:getIsServer()) or (g_server ~= nil)
    if not isServer and (mission == nil or mission.isMissionStarted ~= true) then
        return false
    end
    if weather.forecastItems == nil or weather.forecastItems[1] == nil then
        return false
    end
    return true
end

local function getSnowScaleFromWeather()
    local env = g_currentMission and g_currentMission.environment
    local weather = env and env.weather
    if RHM_MoistureSystem.isNativeWeatherReady(weather) and weather.getSnowFallScale then
        return math.max(0.0, weather:getSnowFallScale() or 0.0)
    end
    return 0.0
end

local function getPeriodTimeScale()
    local env = g_currentMission and g_currentMission.environment
    local daysPerPeriod = (env and env.daysPerPeriod) or 1
    local clamped = math.max(1, math.min(5, daysPerPeriod))
    -- Slight damping on multi-day months so drying/soaking stays balanced
    return 1.0 / (clamped ^ 0.45)
end

-- Reads native FS25 weather sensors cleanly without pcall
local function readNativeWeatherSensors()
    local env = g_currentMission and g_currentMission.environment
    local weather = env and env.weather
    local rainScale = 0.0
    local snowScale = 0.0
    local hailScale = 0.0
    local isRaining = false
    local tempC = 18.0
    local weatherType = nil
    local windSpeed = 2.5
    local groundWetness = 0.0
    local timeSinceRainMin = 9999.0

    if RHM_MoistureSystem.isNativeWeatherReady(weather) then
        if weather.getRainFallScale then
            rainScale = math.max(0.0, weather:getRainFallScale() or 0.0)
        end
        if weather.getSnowFallScale then
            snowScale = math.max(0.0, weather:getSnowFallScale() or 0.0)
        end
        if weather.getHailFallScale then
            hailScale = math.max(0.0, weather:getHailFallScale() or 0.0)
        end
        if weather.getIsRaining then
            isRaining = (weather:getIsRaining() == true)
        end
        if rainScale > 0.03 or snowScale > 0.03 or hailScale > 0.03 then
            isRaining = true
        end
        if weather.getCurrentTemperature then
            local t = weather:getCurrentTemperature()
            if type(t) == "number" then
                tempC = t
            end
        elseif weather.temperatureUpdater and type(weather.temperatureUpdater.currentTemperature) == "number" then
            tempC = weather.temperatureUpdater.currentTemperature
        end
        if weather.getCurrentWeatherType then
            weatherType = weather:getCurrentWeatherType()
        end
        if weather.windUpdater and type(weather.windUpdater.currentVelocity) == "number" then
            windSpeed = math.max(0.0, weather.windUpdater.currentVelocity)
        end
        if weather.getGroundWetness then
            groundWetness = clamp(weather:getGroundWetness() or 0.0, 0.0, 1.0)
        end
        if weather.getTimeSinceLastRain then
            local tsr = weather:getTimeSinceLastRain()
            if type(tsr) == "number" then
                timeSinceRainMin = math.max(0.0, tsr)
            end
        end
    end

    local precipIntensity = clamp(rainScale + (snowScale * 0.55) + (hailScale * 0.50), 0.0, 1.2)
    return precipIntensity, isRaining, tempC, weatherType, windSpeed, groundWetness, timeSinceRainMin
end

-- Smooth seasonal solar elevation curve [0..1] using monthly sunrise/sunset/peak
local function solarCurveAt(hour, month)
    local h = hour % 24.0
    local m = month or getCurrentMonth()
    local p = MONTHLY_SOLAR_PARAMS[m] or MONTHLY_SOLAR_PARAMS[6]
    if h <= p.sunrise or h >= p.sunset then
        return 0.0
    end
    local frac = (h - p.sunrise) / math.max(0.5, p.sunset - p.sunrise)
    return math.max(0.0, p.peak * math.sin(frac * math.pi))
end

-- Cloud cover drying multiplier from native WeatherType enum
local function cloudSunFactor(weatherType)
    if WeatherType ~= nil and weatherType ~= nil then
        if weatherType == WeatherType.SUN then
            return 1.00
        elseif weatherType == WeatherType.PARTIALLY_CLOUDY then
            return 0.78
        elseif weatherType == WeatherType.CLOUDY then
            return 0.48
        elseif weatherType == WeatherType.RAIN or weatherType == WeatherType.THUNDER
            or weatherType == WeatherType.SNOW or weatherType == WeatherType.HAIL then
            return 0.15
        end
    end
    return 0.85
end

-- Smooth diurnal temperature wave anchored so offset at `curHour` is 0.0
local function estimateForecastTempC(baseTempC, curHour, simHour, weatherType, month)
    local m = month or getCurrentMonth()
    local amp = 3.5
    if WeatherType ~= nil and weatherType == WeatherType.CLOUDY then
        amp = 2.4
    elseif WeatherType ~= nil and weatherType == WeatherType.SUN and m >= 5 and m <= 9 then
        amp = 4.5
    elseif m == 12 or m == 1 or m == 2 then
        amp = 2.4
    end
    -- Coolest before dawn (~05:00), warmest mid-afternoon (~15:00)
    local curWave = math.cos(((curHour % 24.0) - 15.0) * 0.2617993877991494)
    local simWave = math.cos(((simHour % 24.0) - 15.0) * 0.2617993877991494)
    return baseTempC + (simWave - curWave) * amp
end

-- Equilibrium morning/evening dew curve (0..0.96), anchored to seasonal sunrise/sunset:
-- Peaks around [sunrise-1.5, sunrise+0.5], evaporates over 4.5h after sunrise, builds from sunset-2.0h.
local function equilibriumDewAt(hour, tempC, weatherType, windSpeed, month)
    local h = hour % 24.0
    local m = month or getCurrentMonth()
    local p = MONTHLY_SOLAR_PARAMS[m] or MONTHLY_SOLAR_PARAMS[6]
    local sr = p.sunrise
    local ss = p.sunset
    local peakStart = (sr - 1.5) % 24.0
    local peakEnd = (sr + 0.5) % 24.0
    local evapEnd = (peakEnd + 4.5) % 24.0
    local buildStart = (ss - 2.0) % 24.0
    local buildEnd = (ss + 1.0) % 24.0

    local baseDew = 0.0
    if h >= peakStart and h < peakEnd then
        baseDew = 0.88
    elseif h >= peakEnd and h < evapEnd then
        local f = (h - peakEnd) / 4.5
        baseDew = 0.88 * (1.0 - f * f * (3.0 - 2.0 * f))
    elseif h >= evapEnd and h < buildStart then
        if WeatherType ~= nil and weatherType == WeatherType.CLOUDY and tempC < 15.0 then
            baseDew = 0.08
        else
            baseDew = 0.0
        end
    elseif h >= buildStart and h < buildEnd then
        local f = (h - buildStart) / 3.0
        baseDew = 0.26 * (f * f * (3.0 - 2.0 * f))
    else
        local span = (peakStart - buildEnd) % 24.0
        if span < 0.5 then span = 0.5 end
        local sinceBuild = (h - buildEnd) % 24.0
        baseDew = 0.26 + 0.62 * clamp(sinceBuild / span, 0.0, 1.0)
    end

    -- Cool air holds heavier condensation; dry sub-zero air limits fresh liquid dew buildup
    local coldBonus = (tempC < 13.0 and tempC > -3.0) and math.min(0.10, (13.0 - tempC) * 0.012) or 0.0
    local dryFrostDamp = (tempC <= -3.0 and (WeatherType == nil or weatherType == WeatherType.SUN or weatherType == WeatherType.PARTIALLY_CLOUDY)) and 0.78 or 1.0
    local windDamp = clamp(1.0 - math.max(0.0, (windSpeed or 2.0) - 3.5) * 0.04, 0.72, 1.0)
    local cloudHold = (WeatherType ~= nil and weatherType == WeatherType.CLOUDY and h >= peakEnd and h < (peakEnd + 7.0)) and 1.22 or 1.0

    return clamp((baseDew + coldBonus * (baseDew > 0.01 and 1.0 or 0.40)) * windDamp * cloudHold * dryFrostDamp, 0.0, 0.96)
end

-- Hourly drying rates for each physical layer (fraction per in-game hour)
local function computeDryingRates(hour, tempC, weatherType, windSpeed, month)
    local sun = solarCurveAt(hour, month) * cloudSunFactor(weatherType)
    local tempMult
    if tempC < 0.0 then
        -- Smooth sub-zero lock so frozen dew/hoarfrost and frozen soil do not evaporate artificially
        tempMult = clamp(0.24 + tempC * 0.04, 0.08, 0.24)
    else
        tempMult = clamp(0.55 + (tempC - 10.0) * 0.035, 0.24, 1.65)
    end
    local windMult = clamp(0.85 + (windSpeed or 2.0) * 0.055, 0.85, 1.45)

    -- Seasonal soil evaporation factor: midsummer (Jun-Aug) dries much faster than late autumn/winter
    local seasonSoilMult = 1.0
    if month == 6 or month == 7 or month == 8 then
        seasonSoilMult = 1.25
    elseif month == 10 or month == 11 then
        seasonSoilMult = 0.68
    elseif month == 12 or month == 1 or month == 2 then
        seasonSoilMult = 0.45
    end

    local strawDryPerHour = (0.045 + 0.34 * sun) * tempMult * windMult
    local grainDryPerHour = (0.025 + 0.21 * sun) * tempMult * (0.90 + (windMult - 0.85) * 0.6)
    local soilDryPerHour  = (0.012 + 0.075 * sun) * tempMult * windMult * seasonSoilMult

    return strawDryPerHour, grainDryPerHour, soilDryPerHour
end

-- ============================================================================
-- INSTANCE LIFECYCLE
-- ============================================================================


RH_MoistureWeatherSim.getCurrentGameMinutes = getCurrentGameMinutes
RH_MoistureWeatherSim.getCurrentHour = getCurrentHour
RH_MoistureWeatherSim.getCurrentMonth = getCurrentMonth
RH_MoistureWeatherSim.readNativeWeatherSensors = readNativeWeatherSensors
RH_MoistureWeatherSim.solarCurveAt = solarCurveAt
RH_MoistureWeatherSim.cloudSunFactor = cloudSunFactor

function RHM_MoistureSystem:seedFromNativeEngine()
    local precip, isRaining, tempC, weatherType, windSpeed, groundWetness, timeSinceRainMin = readNativeWeatherSensors()
    local hour = getCurrentHour()
    local month = getCurrentMonth()
    local eqDew = equilibriumDewAt(hour, tempC, weatherType, windSpeed, month)

    if isRaining or precip > 0.05 then
        self.strawWetness = math.max(0.85, eqDew)
        self.cropRainRetention = 0.72
        self.soilWetness = math.max(0.62, groundWetness)
        self.drynessIndex = 0.0
    elseif timeSinceRainMin < 480.0 then
        -- Recent rain within last 8 in-game hours: decay proportionally
        local hoursAgo = timeSinceRainMin / 60.0
        local grainDecay = clamp(1.0 - (hoursAgo / 5.5), 0.0, 0.85)
        local strawDecay = clamp(1.0 - (hoursAgo / 3.5), 0.0, 0.90)
        local soilDecay  = clamp(0.82 - (hoursAgo / 16.0), 0.24, 0.82)
        self.strawWetness = math.max(eqDew, strawDecay)
        self.cropRainRetention = grainDecay
        self.soilWetness = math.max(soilDecay, groundWetness)
        self.drynessIndex = 0.0
    else
        self.strawWetness = eqDew
        self.cropRainRetention = 0.0
        self.soilWetness = clamp(0.22 + groundWetness * 0.55, 0.16, 0.85)
        if timeSinceRainMin >= 720.0 and tempC >= 25.0 then
            self.drynessIndex = clamp((tempC - 24.0) * 0.06, 0.0, 0.45)
        else
            self.drynessIndex = 0.0
        end
    end

    if tempC < -0.5 then
        self.soilFrost = clamp((-tempC - 0.5) * 0.14, 0.0, 0.65)
    else
        self.soilFrost = 0.0
    end

    self.lastGameMinutes = getCurrentGameMinutes()
    self.lastPrecipIntensity = precip
    self.lastIsRaining = isRaining
    self.lastTempC = tempC
    self.lastWindSpeed = windSpeed
    self.lastWeatherType = weatherType
    self.isInitialized = true
    rhm_log(string.format(
        "RHM [Moisture]: Seeded native 3-layer state (straw=%.2f, grainRain=%.2f, soil=%.2f, dry=%.2f, frost=%.2f, groundWet=%.2f, tsr=%.0fm)",
        self.strawWetness, self.cropRainRetention, self.soilWetness, self.drynessIndex, self.soilFrost, groundWetness, timeSinceRainMin
    ))
end

function RHM_MoistureSystem:onMissionLoaded()
    if not self.loadedFromSave then
        self:seedFromNativeEngine()
    else
        self.lastGameMinutes = getCurrentGameMinutes()
        self.isInitialized = true
    end
end

-- ============================================================================
-- SERVER SIMULATION STEP (3-LAYER WEATHER PHYSICS)
-- ============================================================================

function RHM_MoistureSystem:advanceByGameMinutes(dtMinutes, precip, isRaining, tempC, weatherType, windSpeed, groundWetness, month)
    if dtMinutes <= 0.0 then
        return
    end
    local periodScale = getPeriodTimeScale()
    local multiDayScale = getMultiDayTimeScale()
    local curHour = getCurrentHour()
    local snowScale = getSnowScaleFromWeather()

    -- Integrate in <= 15 game-minute substeps so sleeping/fast-forwarding stays accurate
    local startHour = curHour - (dtMinutes / 60.0)
    local remaining = dtMinutes
    local steps = 0

    while remaining > 0.0001 and steps < 96 do
        steps = steps + 1
        local stepMin = math.min(15.0, remaining)
        local stepHours = stepMin / 60.0
        local midHour = (startHour + (stepMin * 0.5) / 60.0) % 24.0
        local sun = solarCurveAt(midHour, month) * cloudSunFactor(weatherType)
        local eqDew = equilibriumDewAt(midHour, tempC, weatherType, windSpeed, month)
        local strawDry, grainDry, soilDry = computeDryingRates(midHour, tempC, weatherType, windSpeed, month)

        -- 0. Thermal-inertia topsoil freezing (0..1): wetter soil freezes harder; sun & warm air thaw it
        if tempC < 0.0 then
            local freezeRate = ((math.abs(tempC) * 0.055) + 0.035) * (0.70 + 0.60 * self.soilWetness) * multiDayScale
            self.soilFrost = clamp((self.soilFrost or 0.0) + freezeRate * stepHours, 0.0, 1.0)
        elseif tempC > 0.5 or sun > 0.35 then
            local thawRate = ((math.max(0.0, tempC - 0.5) * 0.095) + (0.065 * sun)) * multiDayScale
            self.soilFrost = clamp((self.soilFrost or 0.0) - thawRate * stepHours, 0.0, 1.0)
        end
        if (self.soilFrost or 0.0) >= 0.35 then
            soilDry = soilDry * 0.10
        end

        if isRaining or precip > 0.03 then
            local pStrength = math.max(0.25, precip)
            -- Straw/stalks saturate in ~18-22 game minutes of full rain
            local strawGain = (3.0 * pStrength) * stepHours * periodScale
            -- Grain absorbs deeper rain over ~35-45 game minutes
            local grainGain = (1.55 * pStrength) * stepHours * periodScale
            -- Soil soaks slowly over ~90-120 game minutes
            local soilGain  = (0.58 * pStrength) * stepHours * periodScale

            self.strawWetness = clamp(self.strawWetness + strawGain, eqDew, 1.0)
            if snowScale > 0.03 and self.strawWetness < 0.45 then
                self.strawWetness = 0.45
            end
            self.cropRainRetention = clamp(self.cropRainRetention + grainGain, 0.0, 1.0)
            self.soilWetness = clamp(math.max(self.soilWetness + soilGain, groundWetness * 0.85), 0.10, 1.0)
            self.drynessIndex = math.max(0.0, (self.drynessIndex or 0.0) - (1.20 * pStrength * stepHours))

            self.lastStrawDeltaPerHour = 3.0 * pStrength * periodScale
            self.lastGrainDeltaPerHour = 1.55 * pStrength * periodScale
            self.lastSoilDeltaPerHour  = 0.58 * pStrength * periodScale
        else
            -- 1. Straw/Surface wetness: dries down toward equilibrium dew, or builds gently as evening dew settles
            local prevStraw = self.strawWetness
            if self.strawWetness > eqDew then
                self.strawWetness = math.max(eqDew, self.strawWetness - (strawDry * stepHours))
            elseif self.strawWetness < eqDew then
                -- Dew settles smoothly (~0.38/h)
                self.strawWetness = math.min(eqDew, self.strawWetness + (0.38 * stepHours))
            end
            if snowScale > 0.03 and self.strawWetness < 0.45 then
                self.strawWetness = 0.45
            end

            -- 2. Grain internal rain retention: dries steadily toward 0
            local prevGrain = self.cropRainRetention
            if self.cropRainRetention > 0.0 then
                self.cropRainRetention = math.max(0.0, self.cropRainRetention - (grainDry * stepHours * periodScale))
            end

            -- 2b. Drought / over-dry accumulation strictly from live heat, sun, wind, and absence of rain
            if tempC >= 22.0 and sun >= 0.25 and self.cropRainRetention < 0.05 and self.strawWetness < 0.30 then
                local heatDrive = clamp((tempC - 21.0) / 11.0, 0.05, 1.35)
                local windBoost = 0.85 + math.min(0.45, (windSpeed or 2.0) * 0.05)
                local dryGain = (0.085 * heatDrive * (0.45 + 0.85 * sun) * windBoost) * multiDayScale
                self.drynessIndex = clamp((self.drynessIndex or 0.0) + dryGain * stepHours, 0.0, 1.0)
            elseif tempC < 17.0 or (WeatherType ~= nil and weatherType == WeatherType.CLOUDY and tempC < 20.0) then
                self.drynessIndex = math.max(0.0, (self.drynessIndex or 0.0) - 0.035 * multiDayScale * stepHours)
            end

            -- 3. Subsurface soil moisture: relaxes slowly toward seasonal dry floor lowered during drought
            local baseSoilFloor = (month >= 6 and month <= 8) and 0.14 or ((month >= 10 or month <= 2) and 0.25 or 0.18)
            local soilFloor = math.max(0.04, baseSoilFloor - 0.09 * (self.drynessIndex or 0.0))
            local prevSoil = self.soilWetness
            if self.soilWetness > soilFloor then
                self.soilWetness = math.max(soilFloor, self.soilWetness - (soilDry * stepHours * periodScale))
            elseif self.soilWetness < soilFloor then
                self.soilWetness = math.min(soilFloor, self.soilWetness + (0.015 * stepHours))
            end
            -- Respect native engine ground wetness if higher (e.g. map started wet)
            if groundWetness > 0.05 and (groundWetness * 0.80) > self.soilWetness then
                self.soilWetness = math.min(1.0, self.soilWetness + ((groundWetness * 0.80) - self.soilWetness) * math.min(1.0, stepHours * 2.0))
            end

            if stepHours > 0.0001 then
                self.lastStrawDeltaPerHour = (self.strawWetness - prevStraw) / stepHours
                self.lastGrainDeltaPerHour = (self.cropRainRetention - prevGrain) / stepHours
                self.lastSoilDeltaPerHour  = (self.soilWetness - prevSoil) / stepHours
            end
        end

        startHour = startHour + stepHours
        remaining = remaining - stepMin
    end

    local mm = g_realisticHarvestManager and g_realisticHarvestManager.moistureMap
    if mm ~= nil and mm.onMoistureStateChanged ~= nil then
        mm:onMoistureStateChanged()
    end
end

function RHM_MoistureSystem:update(dt)
    local isServer = (g_currentMission and g_currentMission.getIsServer and g_currentMission:getIsServer()) or (g_server ~= nil)
    if not isServer then
        -- MP client: wait until network weather forecast is synced before reading native weather sensors
        if not RHM_MoistureSystem.isNativeWeatherReady() then
            return
        end
        self.clientSensorAccumMs = (self.clientSensorAccumMs or 0) + (dt or 0)
        if not self._clientSensorsSeeded or self.clientSensorAccumMs >= 2000 then
            self.clientSensorAccumMs = 0
            self._clientSensorsSeeded = true
            local precip, isRaining, tempC, weatherType, windSpeed = readNativeWeatherSensors()
            self.lastPrecipIntensity = precip
            self.lastIsRaining = isRaining
            self.lastTempC = tempC
            self.lastWindSpeed = windSpeed
            self.lastWeatherType = weatherType
        end
        return
    end
    if not self.isInitialized then
        self:seedFromNativeEngine()
    end

    self.updateAccumMs = self.updateAccumMs + (dt or 0)
    if self.updateAccumMs >= self.updateIntervalMs then
        self.updateAccumMs = 0

        local nowMin = getCurrentGameMinutes()
        local prevMin = self.lastGameMinutes or nowMin
        local dtMin = nowMin - prevMin
        self.lastGameMinutes = nowMin

        local precip, isRaining, tempC, weatherType, windSpeed, groundWetness = readNativeWeatherSensors()
        self.lastPrecipIntensity = precip
        self.lastIsRaining = isRaining
        self.lastTempC = tempC
        self.lastWindSpeed = windSpeed
        self.lastWeatherType = weatherType

        -- Wrap-around protection across midnight if a time mod resets dayTime cleanly without incrementing day
        if dtMin < -1200.0 and dtMin > -1440.0 then
            dtMin = dtMin + 1440.0
        end

        -- Guard against negative jumps or huge multi-day debug jumps (> 24h capped to 24h)
        if dtMin > 0.0 then
            if dtMin > 1440.0 then
                dtMin = 1440.0
            end
            self:advanceByGameMinutes(dtMin, precip, isRaining, tempC, weatherType, windSpeed, groundWetness, getCurrentMonth())
        end
    end

    -- Periodic multiplayer broadcast only when state changed meaningfully
    if g_server ~= nil and RHM_MoistureSyncEvent ~= nil then
        self.syncAccumMs = self.syncAccumMs + (dt or 0)
        if self.syncAccumMs >= self.syncIntervalMs then
            self.syncAccumMs = 0
            local changed = math.abs(self.strawWetness - self.lastSyncedStraw) >= 0.005
                or math.abs(self.cropRainRetention - self.lastSyncedGrain) >= 0.005
                or math.abs(self.soilWetness - self.lastSyncedSoil) >= 0.005
                or math.abs((self.drynessIndex or 0.0) - (self.lastSyncedDryness or -1)) >= 0.005
                or math.abs((self.soilFrost or 0.0) - (self.lastSyncedFrost or -1)) >= 0.005
            if changed then
                self:broadcastState()
            end
        end
    end
end


local function getForecastWeatherTypeAt(hoursAhead)
    local env = g_currentMission and g_currentMission.environment
    local weather = env and env.weather
    if not RHM_MoistureSystem.isNativeWeatherReady(weather) or not weather.getWeatherObjectByIndex then
        return nil
    end

    local curDay = env.currentMonotonicDay or env.currentDay or 1
    local curDayTime = env.dayTime or (12 * 3600000)
    local targetTotalMs = ((curDay - 1) * 86400000) + curDayTime + (hoursAhead * 3600000)

    for i = 1, #weather.forecastItems do
        local item = weather.forecastItems[i]
        if item and item.startDay ~= nil and item.startDayTime ~= nil and item.duration ~= nil
            and item.season ~= nil and item.objectIndex ~= nil then
            local startMs = ((item.startDay - 1) * 86400000) + item.startDayTime
            local endMs = startMs + item.duration
            if targetTotalMs >= startMs and targetTotalMs < endMs then
                local wObj = weather:getWeatherObjectByIndex(item.season, item.objectIndex)
                if wObj and wObj.objectType ~= nil then
                    return wObj.objectType
                end
            end
        end
    end
    return nil
end

local function isPrecipWeatherType(wType)
    if WeatherType == nil or wType == nil then
        return false
    end
    return wType == WeatherType.RAIN
        or wType == WeatherType.THUNDER
        or wType == WeatherType.SNOW
        or wType == WeatherType.HAIL
end

---EN: Forecasts harvest drying window over the next 18 in-game hours using native weather.forecastItems.
---    Intended for UI / handheld meter / Shift+K / Shift+J calls (not per-frame hot loops).
---UA: Прогнозує вікно висихання на найближчі 18 ігрових годин із урахуванням нативного прогнозу погоди FS25.
function RHM_MoistureSystem:getHarvestWindowForecast(x, z, cropName, machineType, isPickup, overrideCurrentPct, overrideLimitPct)
    local nowSample = self:sampleInto({}, x, z, cropName, machineType, isPickup)
    local profile = self:resolveCropProfile(cropName, machineType, isPickup)
    local effectiveCurrent = (type(overrideCurrentPct) == "number" and overrideCurrentPct > 0)
        and overrideCurrentPct or nowSample.primaryMoisturePct
    local limit = (type(overrideLimitPct) == "number" and overrideLimitPct > 0)
        and overrideLimitPct or profile.limit
    local extDeltaPct = effectiveCurrent - nowSample.primaryMoisturePct

    local result = {
        status = "OPTIMAL",
        currentPct = effectiveCurrent,
        limitPct = limit,
        minDryPct = profile.minDry or 0.0,
        soilFrost = self.soilFrost or 0.0,
        ambientTempC = self.lastTempC or 18.0,
        mode = nowSample.moistureMode,
        trendPerHour = nowSample.trendPerHour,
        dryAtHour = nil,
        hoursUntilDry = nil,
        nextRainInHours = nil,
    }

    local curHour = getCurrentHour()
    local tempC = self.lastTempC or 18.0
    local windSpeed = self.lastWindSpeed or 2.5
    local month = getCurrentMonth()
    local periodScale = getPeriodTimeScale()
    local multiDayScale = getMultiDayTimeScale()
    local minDry = profile.minDry or 0.0

    -- Scan ahead for upcoming rain in native forecast
    for q = 1, 72 do
        local hAhead = q * 0.25
        local fwType = getForecastWeatherTypeAt(hAhead) or self.lastWeatherType
        if isPrecipWeatherType(fwType) then
            result.nextRainInHours = hAhead
            break
        end
    end

    local needThaw = (profile.mode == RHM_MoistureSystem.MODE_SOIL and (self.soilFrost or 0.0) >= 0.28)
    local needDewRecover = ((not needThaw) and minDry > 0.0 and effectiveCurrent < minDry)

    if (not needThaw) and (not needDewRecover) and effectiveCurrent <= limit then
        if self.lastIsRaining then
            result.status = "RAINING"
        elseif result.nextRainInHours ~= nil and result.nextRainInHours <= 2.5 then
            result.status = "RAIN_SOON"
        else
            result.status = "OPTIMAL"
        end
        return result
    end

    if needThaw then
        result.status = "FROZEN"
    elseif needDewRecover then
        result.status = "OVERDRY"
    elseif self.lastIsRaining then
        result.status = "RAINING"
    elseif nowSample.trendPerHour < -0.15 then
        result.status = "DRYING"
    else
        result.status = "WETTING"
    end

    -- Forward-simulate 3 layers + frost + dryness in 15-minute steps (up to 18 hours)
    local simStraw = self.strawWetness
    local simGrain = self.cropRainRetention
    local simSoil = self.soilWetness
    local simDryness = self.drynessIndex or 0.0
    local simFrost = self.soilFrost or 0.0
    local baseNowPct
    if profile.mode == RHM_MoistureSystem.MODE_SOIL then
        baseNowPct = 12.0 + self.soilWetness * 26.0
    elseif profile.mode == RHM_MoistureSystem.MODE_SURFACE or profile.mode == RHM_MoistureSystem.MODE_WINDROW then
        local dryMaskNow = 1.0 - clamp(self.strawWetness * 1.35, 0.0, 1.0)
        baseNowPct = profile.base + profile.rain * math.max(self.cropRainRetention, self.strawWetness * 0.75) + profile.dew * self.strawWetness - (profile.dryDrop or 0.0) * simDryness * dryMaskNow
    else
        local dryMaskNow = 1.0 - clamp(self.strawWetness * 1.35, 0.0, 1.0)
        baseNowPct = profile.base + profile.rain * self.cropRainRetention + profile.dew * self.strawWetness - (profile.dryDrop or 0.0) * simDryness * dryMaskNow
    end
    local siteDeltaPct = nowSample.primaryMoisturePct - baseNowPct
    local wetAmpNow = 0.55 + 0.90 * math.max(self.strawWetness, self.cropRainRetention)
    local baseSoilFloor = (month >= 6 and month <= 8) and 0.14 or ((month >= 10 or month <= 2) and 0.25 or 0.18)

    for q = 1, 72 do
        local hAhead = q * 0.25
        local stepHours = 0.25
        local simHour = (curHour + hAhead) % 24.0
        local fwType = getForecastWeatherTypeAt(hAhead) or self.lastWeatherType
        local willRain = isPrecipWeatherType(fwType)
        local simTempC = estimateForecastTempC(tempC, curHour, simHour, fwType, month)
        local simSun = solarCurveAt(simHour, month) * cloudSunFactor(fwType)
        local eqDew = equilibriumDewAt(simHour, simTempC, fwType, windSpeed, month)
        local strawDry, grainDry, soilDry = computeDryingRates(simHour, simTempC, fwType, windSpeed, month)

        if simTempC < 0.0 then
            local freezeRate = ((math.abs(simTempC) * 0.055) + 0.035) * (0.70 + 0.60 * simSoil) * multiDayScale
            simFrost = clamp(simFrost + freezeRate * stepHours, 0.0, 1.0)
        elseif simTempC > 0.5 or simSun > 0.35 then
            local thawRate = ((math.max(0.0, simTempC - 0.5) * 0.095) + (0.065 * simSun)) * multiDayScale
            simFrost = clamp(simFrost - thawRate * stepHours, 0.0, 1.0)
        end
        if simFrost >= 0.35 then
            soilDry = soilDry * 0.10
        end

        if willRain then
            simStraw = clamp(simStraw + 2.0 * stepHours * periodScale, eqDew, 1.0)
            simGrain = clamp(simGrain + 1.0 * stepHours * periodScale, 0.0, 1.0)
            simSoil  = clamp(simSoil + 0.42 * stepHours * periodScale, 0.10, 1.0)
            simDryness = math.max(0.0, simDryness - 1.20 * stepHours)
        else
            if simStraw > eqDew then
                simStraw = math.max(eqDew, simStraw - strawDry * stepHours)
            else
                simStraw = math.min(eqDew, simStraw + 0.35 * stepHours)
            end
            simGrain = math.max(0.0, simGrain - grainDry * stepHours * periodScale)
            if simTempC >= 22.0 and simSun >= 0.25 and simGrain < 0.05 and simStraw < 0.30 then
                local heatDrive = clamp((simTempC - 21.0) / 11.0, 0.05, 1.35)
                local windBoost = 0.85 + math.min(0.45, (windSpeed or 2.0) * 0.05)
                simDryness = clamp(simDryness + (0.085 * heatDrive * (0.45 + 0.85 * simSun) * windBoost) * multiDayScale * stepHours, 0.0, 1.0)
            elseif simTempC < 17.0 or (WeatherType ~= nil and fwType == WeatherType.CLOUDY and simTempC < 20.0) then
                simDryness = math.max(0.0, simDryness - 0.035 * multiDayScale * stepHours)
            end
            local soilFloor = math.max(0.04, baseSoilFloor - 0.09 * simDryness)
            if simSoil > soilFloor then
                simSoil = math.max(soilFloor, simSoil - soilDry * stepHours * periodScale)
            elseif simSoil < soilFloor then
                simSoil = math.min(soilFloor, simSoil + 0.015 * stepHours)
            end
        end

        local simPct
        local dryMaskSim = 1.0 - clamp(simStraw * 1.35, 0.0, 1.0)
        if profile.mode == RHM_MoistureSystem.MODE_SOIL then
            simPct = 12.0 + simSoil * 26.0 + siteDeltaPct
        else
            local wetAmpSim = 0.55 + 0.90 * math.max(simStraw, simGrain)
            local simSiteDelta = siteDeltaPct * (wetAmpSim / wetAmpNow)
            if profile.mode == RHM_MoistureSystem.MODE_SURFACE or profile.mode == RHM_MoistureSystem.MODE_WINDROW then
                simPct = profile.base + profile.rain * math.max(simGrain, simStraw * 0.75) + profile.dew * simStraw - (profile.dryDrop or 0.0) * simDryness * dryMaskSim + simSiteDelta
            else
                simPct = profile.base + profile.rain * simGrain + profile.dew * simStraw - (profile.dryDrop or 0.0) * simDryness * dryMaskSim + simSiteDelta
            end
        end

        local effSimPct = simPct + extDeltaPct
        local isFrostSafe = (profile.mode ~= RHM_MoistureSystem.MODE_SOIL) or (simFrost < 0.25)
        local isWetSafe = effSimPct <= limit
        local isDrySafe = (minDry <= 0) or (effSimPct >= minDry)
        if (not willRain) and isFrostSafe and isWetSafe and isDrySafe then
            result.hoursUntilDry = hAhead
            result.dryAtHour = simHour
            break
        end
    end

    return result
end

-- ============================================================================
-- SAVEGAME XML PERSISTENCE (STORED INSIDE realisticHarvestingData.xml)
-- ============================================================================

