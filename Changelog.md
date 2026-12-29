# Realistic Harvesting - Changelog

Changelog 1.6.6.0-beta-6:
- CHANGED: Removed the permanent wheel/handbrake lock after a `100%` hard blockage — combines still disengage cruise control and brake to a stop once when jamming, after which the vehicle can be driven freely (e.g. to back out of the crop) while both the combine thresher and attached header remain locked until cleared (`Right Shift + B` or on foot `Right Shift + C`).
- ADDED: Allowed hydraulic feeder/header reversal (`Right Shift + B` and OEM Terminal Reverse button) while backing up at any reverse speed via direct physical reverse-motion detection (`RH_Combine.canReverseFeederMotion`), with automatic hold re-sync when transitioning from braking into reverse.
- FIXED: Blocked header restart (`RH_Cutter:getCanBeTurnedOn`) while the combine is jammed at `100%` so neither the thresher nor the header can be turned on before clearing the blockage.

Changelog 1.6.6.0-beta-5:
- CHANGED: Renamed both 3D handheld moisture probes across code, metadata, documentation, and all 27 languages to clear localized names (Grain Moisture Meter & Soil Moisture Probe), and synchronized README.md, ROADMAP.md, modDesc.xml, and 27-language translations (832 keys) with actual v1.6.6.0-beta-5 physics and UI.
- IMPROVED: Reworked `RH Map` (`Surface Moisture` / `Soil Moisture`) onto an 8-bit (`255`-bin) adaptive static `BitVectorMap` with instant GPU LUT recoloring (`0` Lua cell loops on weather/hour shifts, `0` idle background cost while menu is closed, live `500 ms` updates while open), refreshed linear-RGB palettes, and 1-pass 8-neighbor grid-topology `My Fields` borders (exact uniform `2 m` border width on all sides).
- ADDED: Reverse header and feeder animations during hydraulic clog reversal (`Right Shift + B`) across FS25 `AnimationManager` nodes, `TurnOnVehicle` reels, `SpeedRotatingParts` (`-baseDir`), and combine feeder intake chains/drums (excluding reciprocating knives/blades; locked during Realistic-mode 100% hard blockage and on-foot clearing).
- ADDED: Native full-width cutter/pickup reverse visual controller (`RH_CutterReverseEffect`) covering `MotionPathEffect`, `TypedMotionPathEffect`, `CutterMotionPathEffect`, `VariableMotionPathEffect`, and `MorphPositionEffect`: preserves exact crop type, growth state (including green forage maize), and cut width on live jammed headers while emitting clean dust-only `ParticleEffect` visuals when reversing an already-emptied header at partial clog (`< 100%`).
- IMPROVED: Rebalanced clogging buildup in `RH_CloggingSystem` for realistic time-to-jam pacing: raised pure overload deadband from `95%` to `103%` (clean `0%/s` operation at `100%` target load when calibrated), removed double-stacking on severe calibration risk (`calibRisk > 0.50`, capped `loadEqFactor`), softened slip-clutch runaway (`>= 70%`, `+0.35%/s`), and smoothed chronic approach rate (`1.85%/s`, `/ 32.0`).
- FIXED: Hardened mission-reload cleanup (weed map cache, grain-quality machine cache, API listeners), MP spectator isolation in Shift+J Fields, server/client reverse-feeder state cleanup on exit/disconnect/motion, Independent Header Start Gate 2 cutter checks, knife/shake node standstill during reversal, and post-100%-jam effect speed restoration.
- FIXED: Improved 3D probe usability (non-silo popups allow immediate hold-to-measure re-scan; disabled moisture clears stale silo state), fixed Shift+J RH Map cell-size reference, added nil-guards on OEM reverse / farm-settings events, and refined cross-mod API export & developer documentation.
- FIXED: Replaced bilinear-bleeding 8×8 atlas slices in `RH_ClogClearHUD` progress fill with crisp `RH_UIWidgets.drawCapsuleBar`, and snapped all `RH_DraggableHUD` 1 px horizontal/vertical dividers strictly to integer pixel coordinates so lines never disappear on macOS Metal / Retina displays.

Changelog 1.6.6.0-beta-4:
- CHANGED: Unified the calibration interface on the 4-tab OEM Terminal (`Right Shift + K`) by removing the legacy Classic Tablet renderer and its ESC style selector (`terminalStyle`), keeping the existing controller/input wrapper intact.
- IMPROVED: Added the live clogging root-cause label inside the OEM Terminal Run tab (`>= 35%`, UTF-8 width-fitted) and explicit text-state reset at the end of `draw()`.
- FIXED: Hardened external moisture pricing & container inspection: introduced `hasExternalPricingProvider()` so API-registered providers only suppress RHM moisture quality grading when `External Sync` is active; fixed `getObjectMoisture()` to prevent cross-crop leakage on multi-crop silos and guard `uniqueId`; fixed `ProGrain M1` unset `0.0` moisture override and external-sync badge tracking (`usedExtObj`); enforced `enableMoisture == false` / root-mode handling in `RHM_Api.getContainerQuality` and savegame loading.
- FIXED: Hardened multiplayer sync & spectator isolation: aligned remote client `onReadUpdateStream` skip branch by consuming `fuelUsageLh` (`streamReadUInt16`), hoisted `getVehicleNetObjId`/`findVehicleByUniqueId` above `sendInitialStateToClient` in `RHM_MoistureSystem` (fixes Dedicated Server rejoin crash with wet trailers), and added fail-closed `farmId <= 0` / `SPECTATOR_FARM_ID` checks across `RHM_HarvestTracker` and `RHM_Api`.
- FIXED: Tightened harvester classification across `main.lua`, `rhm_Combine.lua`, `RHM_Configuration.lua`, and `RHM_Api.lua` to exclude cotton transport trailers and normalize lowercase FS25 store category names (`riceharvesters`, `beetharvesters`, `potatoharvesters`, `vegetableharvesters`, `grapeharvesters`, `oliveharvesters`, `sugarcaneharvesters`, etc.).
- ADDED: Added 8 read-only server-setting getters to `RHM_Api` (`getMotorDifficulty`, `getLossDifficulty`, `getAiHelperTuning`, `getAutoResetTripMode`, `isIndependentLaunchEnabled`, `getCloggingMode`, `getClogSensitivity`, `getClogFactors`) and updated `README.md` to reflect all v1.6.6.0 features.

Changelog 1.6.6.0-beta-3:
- ADDED: Official External Moisture Provider API (`RHM_Api.registerMoistureProvider`, `unregisterMoistureProvider`, `getMoistureProvider`, `getActiveMoistureSource`) with priority ordering (`api > global > grain`), per-channel `supportsSoil`/`supportsForage` gating, reusable zero-allocation context table, `RH Map` isolation, and Developer & Modder API integration guide in `README.md`.
- FIXED: Fixed crash in external grain moisture bridge (`invalid argument #1 to 'upper'`) caused by incorrect method-call syntax on `cropByName`, added `getLoad(vehicle, fillUnitIndex)` trailer/container moisture lookup, and corrected high-moisture harvest limit selection (using `max(limit, harvest)` for crops harvested above dry storage base such as maize and rice).
- FIXED: Improved external field/global moisture bridge with silo-extension parent lookup (`getParentSiloForExtension`), numeric `fillTypeIndex` container queries, and lower optimal moisture threshold (`idealMin` / `minDry`) synchronization across HUD, diagnostics, and calibration UI.
- IMPROVED: Upgraded `ProGrain M1` external sync mode to pass `fillUnitIndex` for combine hoppers and trailers and query external container moisture for farm silos; hardened external moisture sanitizers against `NaN` / `±inf` and removed silent `pcall` wrappers so external provider errors report directly with full stack trace.

Changelog 1.6.6.0-beta-2:
- FIXED: Fixed missing Mini-HUD on Dedicated Server and remote multiplayer clients (`isServer == false`) caused by querying native `Weather` methods before network forecast sync completed (`Weather.lua:903` error before `Joined network game`), guarded all native weather queries including `getForecastWeatherTypeAt()` (`RHM_MoistureSystem.isNativeWeatherReady`), and deferred client sensor seeding until forecast data is synced.
- FIXED: Removed sticky `isUpdating` and `isDrawing` re-entry latches in `src/main.lua` by hooking `FSBaseMission.update` / `FSBaseMission.draw` directly, prevented single-frame errors from permanently halting manager updates/HUD, replaced static `controlledHudHooked` fallback with per-frame `_hudLayerDrawn`, aligned `RHM_DraggableHUD` pre-draw hook, and snapped/refreshed the live HUD on `rhmResetHUD`.
- FIXED: Hardened MP client rejoin & Dedicated Server safety: guarded `HUD.COLOR.BACKGROUND`, `rhm_initHudHooks()`, `g_overlayManager:addTextureConfigFile`, and `onCareerMissionInfoSaveToXMLFile`; re-exported `RHM_API`/`RHM_Api` on mission reload; reset/re-targeted `RHMSettingsUI` callbacks via live settings lookup and moved `InGameMenu`/action-event hooks to class-level flags; stopped manual clear sample in `delete()`.
- FIXED: Fixed `Shift+K` crop sync on newly purchased combines for remote MP clients (using `mem:switchCrop()` so Auto-Tune / Factory Reset / Save Profile work immediately), nil-guarded all 11 `g_client:getServerConnection():sendEvent()` calls in `RHM_CombineMemory`, fixed `rhm_load` MP sync, ordered initial MP sync (`Moisture` before `Settings`), and forced client `RH Map` rebake after initial server moisture sync.
- FIXED: Added fail-closed server-side farm ownership/contractor access checks in `RHM_CombineSettingsEvent` (removing redundant dirty-flag double sync) and `RHM_ClogActionEvent` (plus speed/state & proximity validation), clamped `RHM_HarvestFarmSettingsEvent` inputs, isolated MP spectators (`farmId == 0`) from Farm 1 in `RHM_Api`/`Shift+J`, and added `spec.data` client fallbacks on `RHM_Api` getters.
- FIXED: Added MP replication for silo/storage quality batches (`RHM_ContainerQualityEvent` `fuIdx=0`) and persistent interactive multi-crop silo scanning in `ProGrain M1` & `TerraProbe S1` (no auto-close timer, `< N / M >` switcher via arrow keys/`A`/`D`/mouse wheel, crop volume display, probe-type filtering); fixed trailer-to-trailer moisture propagation when `grainQualityMode == 1`, `onVehicleRemoved` `#` key prefix, dormant combine hopper emptying sync, `cloggingSystem.isPlayerReversing` initial sync, OEM Tab 3 `AUTO-LEVEL` badge & wear refresh on MP clients, and server/client guards on diagnostic/moisture console commands.

Changelog 1.6.6.0-beta-1:
- ADDED: Realistic coupled 2-stage combine calibration physics (removing artificial slider green zones) across `grain` (`rotor` <-> `concave/feeder`, `fan` <-> `upperSieve` <-> `lowerSieve` + `tailings` feedback loop + `sieveSpeedBonus`), `root` (excluding `SUGARCANE` from quality), `grape`/`olive`, `forage`, and `cotton`, with `O(1)` analytical Tier 4 strategy optimizer (`Balanced` / `Purity` / `Throughput`), EMA-damped `Auto-Trim` (`±2%` deadband hysteresis), and Tier 3+ live directional Advisor (`▲`/`▼` + root cause).
- ADDED: Built-in dynamic read-only `[FACTORY]` starting presets (`RHM_ProfileManager:getFactoryProfiles` / `getDisplayProfiles`) generated for all compatible vanilla and modded map crops, loadable from Tier 1 in both OEM Terminal (`Tab 4`) and Classic Tablet (`PROFILES`), plus `Factory` reset buttons.
- IMPROVED: Redesigned OEM Terminal (`Tab 2` left instrument card) and Classic Tablet (`drawParameterRowFigma`) around rounded matte surfaces, `SEP` / `CLN` / `TAILINGS` capsule monitor bars, subtle neutral factory `Base` tick markers, Bunker Quality card (hiding elevator `%` modifiers in `Analytics Only` mode), UTF-8-safe width fitting, and unified Tier 1–4 gating (unlocking Loss/Quality telemetry at Tier 2).
- FIXED: Fixed critical audit bugs across grading, persistence, MP sync, probes, and analytics: removed uninitialized `self.dirtyFarms` crash on graded elevator sales (`RHM_HarvestTracker`), saved `grainQualityMode` as int in `settings.xml` (`RHM_SettingsManager`), registered only placeable-owned storages via `ipairs` + `:con:1` (`RHM_GrainQualityManager`), raised standard baseline to Class 2 (`2.5% / 2.8%`) closing a `+5%` buy/sell exploit, guarded `rhm_Combine:addFillUnitFillLevel` to grain hopper only so empty fuel/DEF never wipes hopper quality, prevented root soil moisture from leaking into grain quality grades, fixed OEM `tailingsRatio` `100x` scaling bug, unified `feeder`/`concave` across all crop profiles and savegames, keyed `_pendingSales` per `(farmId, fillTypeIdx)` with dual bonus/penalty money notifications and untracked train wagon weighting, persisted `#fillTypeName` in XML, added `VEHICLE_REMOVED` / `dischargeToGround` cleanup, fixed `RHM_ElevatorReceiptEvent` spectator farm filtering, synced `sepLossPct`/`clnLossPct` and `seasonHistory` quality sums across MP streams, fixed Classic Strategy vs `CLOG RISK` overlap, fixed `RHM_HarvestHistoryAnalytics` early return & `RHM_HarvestHistoryFields` quality propagation, and fixed 3D probe root/silo trailer handling & green soil styling.
- ADDED: Asymmetric threshing physics, tailings return load, and unified crop quality grading (`Class 1`..`4` with elevator tariffs `+5%` / `0%` / `-8%` / `-16%`) across `grain` (trash / cracked / tailings), `root` (dirt tare / bruised), and `grape` / `olive` (leaves / bruised), while `forage` and `cotton` cleanly report `N/A`.
- ADDED: Full transport, storage, and selling chain quality tracking (`RHM_GrainQualityManager`, `RHM_ContainerQualityEvent`, `RHM_ElevatorReceiptEvent`) keyed per vehicle compartment (`uniqueId#fillUnitIndex`) and per placeable storage (`placeableUniqueId`), including off-map train sales, multi-extension silo blending, commercial baseline on purchases/refills, savegame XML persistence (`realisticHarvesting.grainQuality`), and debounced elevator receipt notifications with 3-layer contract protection and dedicated finance lines.
- ADDED: `Grain Quality & Elevator Grading` server setting (`grainQualityMode`: `Off` / `Analytics Only` / `Full`, default `Full`) across all 7 layers (settings model, XML persistence, MP sync, ESC UI, `RHM_Api`, 27 translations, and physics/economy consumer).
- ADDED: Zero-double-penalization interoperability with external moisture providers (skips RHM moisture grading penalty when an external provider handles moisture/drying charges) and public `RHM_Api.getContainerQuality(vehicle, fillUnitIndex)`.
- ADDED: Tier 4 Harvest Strategy selector (`Balanced` / `Purity` / `Throughput`) with MP sync (`RHM_CombineSettingsEvent`), integrated into both OEM Terminal (`Tab 1`) and Classic Tablet (strategy cycle pill).
- ADDED: Crop quality readouts across all UI surfaces: OEM Terminal (`Tab 2` recessed Quality & Tailings strip), Classic Tablet (`PREDICTED LOSS` card badge & breakdown), 3D Handheld Probes (`ProGrain M1` & `TerraProbe S1` 5-row container popup), and `Shift+J` Harvest Records (`Trip`, `Fields Dossier`, and `Analytics` seasonal quality & elevator bonus/deduction summary).
- ADDED: Bold `REALISTIC HARVESTING` + dynamic version (`RHM_Api.VERSION`) branding across all three UI surfaces without modifying `tablet_frame.dds` or `rhm_atlas.dds`:
  - Mini-HUD (`RHM_DraggableHUD`): Always-visible bold top header strip with lime notch, `REALISTIC HARVESTING` label, and live version readout; updated height calculation, F1 / Control Group zero-overlap docking, custom-position & overflow clamps, click hit-testing (header ignores cell cycling while remaining draggable), and updated green magnetic snap placeholder (`snapRadiusY` adjusted for the taller panel).
  - Calibration Terminal (`Right Shift + K`, `RHM_CombineCalibrationGUI`): Expanded artboard to `802x601` (`topBarShift = 28`), moved the `[X]` close button up into the new top brand strip alongside the bold title and version pill, stretched the vehicle name and telemetry pills across the full row width, replaced all hardcoded `573.0` values with `artboardH`, and synced default docking & snap placeholder dimensions from frame 1.
  - Harvest Records (`Right Shift + J`, `RHM_HarvestHistoryGUI`): Added a single shared top-right brand badge (`rhmBrandBadge`) anchored at a fixed screen position across all 5 tabs (including `RH Map`), dynamically populated from `RHM_Api.VERSION` and sized to fit `-beta-*` labels cleanly.

Changelog 1.6.5.4:
- ADDED: Native 3-layer moisture & terrain microclimate system (`Grain`, `Straw/Dew`, `Soil`) with diurnal weather curves, elevation/slope/edge microclimate adjustments, drying window forecasts, selectable `Built-in (RHM)` / `External Sync` source toggle, combine hopper & trailer moisture tracking (`RHM_ContainerMoistureEvent`, persisted in `realisticHarvestingData.xml`), and full `OFF` enforcement across probes, HUD, `Shift+K`, Green Zones, and `RHM_Api`.
- ADDED: Two redesigned 3D handheld moisture probes (`RHM ProGrain M1` & `RHM TerraProbe S1`) with 1024px PBR textures, external binary `.i3d.shapes` geometry, animated screw-down lid on `ProGrain M1`, backlit zero-lag 3D LCD readouts, custom 2D audio, and centered result popups. `TerraProbe S1` samples soil, windrows, and bales (filtering out non-crop heaps), while `ProGrain M1` ignores harvested stubble.
- ADDED: Fullscreen `RH Map` tab inside `Shift+J` with 3 switchable layers (`Surface Moisture`, `Soil Moisture`, `My Fields`), ground-truth 4-connected `RHM_FieldScanner` (merged clusters, custom player-plowed plots, active contracts), smoothed native contours, live field inspector, and two-phase load-screen prewarming.
- ADDED: Universal 3D Body Gyroscope hillside & slope loss physics (`Roll` `4.0°` / `Pitch` `6.5°` separation, terrain vs. body tilt comparison, `AL` leveling detection, `RHM_Api.getSlopeAngle` / `RHM_Api.getSlopeTelemetry`, and live `rhmDiag` readouts).
- ADDED: `Independent Header Start` (`enableIndependentLaunch`) setting in ESC Game Settings with instant live cutter state updates and multiplayer sync.
- ADDED: Tramline hysteresis & clear-space confirmation for the `Adaptive (Look-Ahead)` speed governor (3-pass x 5-point look-ahead up to `9.0 m`, `2.4s` gap hold, adaptive underload confirmation, downward-only speed blending) to prevent erratic surging/braking across tramlines.
- IMPROVED: Rebalanced moisture physics around a unified 3-zone `+4.0%` Yellow -> Red threshold (`0.012 / 0.024` grain drag capped at `+32%`), removed Tier 4 and rotor drag bypass shortcuts, scaled straw chopper power by harvest index, aligned `Shift+K` `PREDICTED LOSS` with live 3-zone moisture loss, and added `1.35x` `Realistic` difficulty scaling on moisture, slope, and calibration losses.
- IMPROVED: Reworked clogging around an equilibrium curve (preventing inevitable linear climb to `100%` in damp crops while preserving real overload/surge/weed risks) and updated HUD clogging badges (`CLOG` / `SLIP` / `JAMMED` / `REV`).
- IMPROVED: Redesigned `Farm Fields` (`Shift+J`) with clean deduplicated field cards, status-priority sorting, distinct `[Active Contract]` / `[Past Contract]` ownership classification, clear lifecycle statuses (`Ready`, `Growing`, `Withered`, `Tilled / Bare`, `In Progress`, `Harvested`, `Ended`), and an in-place `Field Dossier` with nested straw tracking and accurate operation logs.
- IMPROVED: Combine moisture sensor now updates only during active crop intake (instead of continuously while parked/idling).
- IMPROVED: Replaced periodic polling loops with event-driven / dirty-flag updates (`blockedCombines` registry, `MissionStartedEvent` / `MissionFinishedEvent` / `MISSION_DELETED`, `dataVersion` dirty gating, `HOUR_CHANGED` moisture rebakes), time-sliced map/scanner jobs (`bakeRowChunk`, `stepFieldsPass1Bake`, `stepStandingRefreshJob`), and expanded `rhmPerf` profiler buckets.
- IMPROVED: Upgraded ESC In-Game Help Guide to 13 structured pages, reorganized ESC settings into thematic sections (`Physics & Speed`, `Environment & Field Factors`, `Clogging`, `Controls, AI & Trip`, `HUD & Visuals`, `Units & Hints`, `Audio`), and refined terminology, hints, and translations across all 27 languages (`827` keys per file, UTF-8 without BOM), unifying electronics tiers (`Tier 1: Mechanical`, `Tier 2: Loss Sensors`, `Tier 3: Yield & Moisture Telemetry`, `Tier 4: Auto-Optimize Pro`, `AUTO-TUNE`), governor names (`Adaptive (Look-Ahead)`, `By Machine Tier`, `Classic`), off-base parked/idle Fleet statuses, and `RH:` input binding prefixes.
- REMOVED: Removed `Drop Pile on Reverse` (`clogDropPile`) and `Clogging for AI Helpers` (`clogAiMode`) options and related logic; AI workers are now immune to clogging so hired helpers do not stall or jam mid-field.
- FIXED: Fixed delayed bunker grain deliveries (`loadingDelaySlots`) by separating instant cutterbar/rotor flow from delayed bunker accounting (eliminating 2–4s row-entry lag without double-counting), and fixed sorghum/sunflower chopper load, multi-crop/root/forage/cane physics, and combine `onLoad` HUD crash.
- FIXED: Fixed consistent `Esc` and keybind toggle closing for both Calibration Terminal (`Right Shift + K`) and Harvest Records (`Right Shift + J`), suppressing the FS25 pause menu on `Esc` release when closing the terminal, and fixed post-AI stop telemetry reset (`#90`).
- FIXED: Hardened multiplayer stream sync with nil-guards on `streamReadString` handlers and consolidated combine `dirtyFlag` to a single bit; fixed pickup/header working-width fallback (measuring string specs and 3D `workAreas`, checking `isPickup` before `isForageCutter`).
- FIXED: Fixed probe `populateCropReading` registration, double-tilde forecast formatting, midnight rollover in diurnal moisture, `moistureSource` integer persistence in `settings.xml`, MP client weather/trend parity, AI `Keep Player Settings` & Tier 4 `updateAutoTrim` respect, concurrent multi-combine field `Session Duration`, 2D text render state isolation (`RenderText.VERTICAL_ALIGN_BASELINE`), and GIANTS TestRunner DDS/Lua compliance.

Changelog 1.6.5.3:
- ADDED: Selectable `Speed Governor Mode` (`Predictive PI`, `Tier-Based`, `Classic`) with crop look-ahead scanning, lead-damped crop entry, and diagnostic governor tracing (`RHM_LoadCalculator`).
- ADDED: Global server toggle `Weed Speed Relief & Early AI Slowdown` (`enableWeedSlowdown`, default ON) in game settings with multiplayer sync, `RHM_Api.isWeedSlowdownEnabled()`, and 27-language localization. Gently lowers target engine load in dense weeds (`-14%` max, floored at `58%`) and lets AI workers ease speed early during `SLUG` warnings (`35%–65%`).
- ADDED: Automatic external mod identification in runtime integrity and conflict warnings (`RHM_ModCompatibility`, `InfoDialog`, `log.txt`), resolving overriding mod names/titles across function environments, upvalue chains, and loaded addon signatures with localized details across all 27 languages (617 keys per file).
- ADDED: Per-cell HUD display mode persistence in `client.xml` (`RHM_DraggableHUD` & `RHM_SettingsManager`) and scrollable `PROFILES` list with mouse-wheel support and clean legacy-preset isolation (`RHM_CombineCalibrationGUI`, `RHM_ProfileManager`).
- IMPROVED: Default `targetEngineLoad` raised from `85%` to `90%` across combine presets, API defaults, HUD/dashboard defaults, and multiplayer event sync.
- IMPROVED: Rebalanced forage harvesters — reduced wide forage header power draw corridor (`11–16 HP/m`), tuned direct-cut forage energy, lowered forage clogging rate (`typeMult: 1.12 -> 0.96`), and unified nominal `HP/(t/h)` capacity fallbacks per machine type.
- IMPROVED: Wear provider integration & engine HP resolution — wired `getPowerDemandFactor` in `RHM_LoadCalculator`, added towing-carrier fallback for trailed harvesters, tracked `motor.powerMultiplier` changes in HP cache, preserved real physical HP across difficulty modes via `demandScale`, and refreshed parked HP immediately in `Shift+K` after workshop repairs or tuning.
- IMPROVED: `rhm_Combine.getLiveWeedRatio()` queries optional external crop-protection state via `g_currentMission.soilFertilityManager`, scaling down residual density-map weed detections when active herbicide protection is present; raised `RHM_CloggingSystem` weed wrapping threshold to `>=78%` load in dry crops (`>=65%` damp).
- IMPROVED: Faster feeder reverse clearing (`RShift+B`) at `100%` blockage with smooth state step-down in reverse mode, more reliable on-foot clearing proximity detection (`RShift+C`), and active/selected machine scoping for `rhmDiag` `[REC]` and `[SNAP]`.
- IMPROVED: Re-exported `icon_FS25_RealisticHarvesting.dds` as crisp `512x512` `DXT1` without mipmaps (`131,200` bytes) and standardized overlay paths to `.png`.
- FIXED: Restored `firstAttachedCutter` resolution in `rhm_Combine:getSpeedLimit` (resetting `genuineSpeedLimit` cleanly when swapping headers), fixed `headerHp` forwarding into `calculateSpeedLimit` look-ahead prediction, and cleaned up dead UI palette / unused local references.

Changelog 1.6.5.2 (beta-6, testers):
- IMPROVED: Engine load physics rewritten. How hard a machine works is now calculated from the real crop data of the game (crop density, how much it yields per square metre, straw/stem amount, stem height) instead of a fixed number per crop. In simple words: heavy, bulky crops (sugar beet, silage maize, grass swaths) and light, thin crops (cotton, spinach, beans) now load the engine in a realistic way for their own harvester type (combine, forage harvester, root harvester, cotton picker, grape/olive). Higher yield in the field (fertilizer, Precision Farming) now raises total power use but lowers the power needed per ton, like in real life.
- IMPROVED: Forage harvesters show their power split (feed rolls / chopping drum / blower), and grass pickups choke earlier when you feed them a very heavy swath.
- IMPROVED: Root harvesters (beet, potato, carrot, onion) now also pay for digging in the soil; wet soil sticks to the machine and adds extra load, which a well-tuned cleaning turbine reduces. Surface vegetables (beans, peas, spinach) do not dig, so no soil load.
- IMPROVED: Weeds add extra load to the header and to the threshing drum, and clogging adds extra drag. All of it is visible in the diagnostics window.
- IMPROVED: Crop weights (density) updated for more realistic numbers (e.g. barley, canola, rice, sorghum) and added for root crops, vegetables, cotton, cane, grapes and olives.
- IMPROVED: Speed governor keeps the machine near its target load more steadily when you enter a field or switch crops.
- ADDED: Calibration tablet (`Right Shift + K`, ALL tab) now shows a short live hint next to SEPARATION and CLEANING, for example "TIGHT CONCAVE / HIGH DRAG" or "HIGH AIRFLOW / BLOWOUT LOSS", so you can see what is wrong with your settings. Green = OK, yellow = small problem, red = big problem.
- IMPROVED: "Predicted loss" on the tablet now works for forage harvesters too (only cotton pickers show N/A).
- ADDED: Cab dashboard bridge (`RHM_DashboardBridge`): live `rhm.*` values (load, target load, moisture, flow, losses, clogging and more) for 3D dashboards in cabs, with no extra lag.
- FIXED: Folded or raised headers are now detected properly (including root-crop headers that fold in the middle) and the header no longer counts as "working" while folded. Short gaps between rows no longer reset the load to 0.
- FIXED: Combined headers with a fruit preparer (e.g. beet toppers) stop working when the machine is clogged, reversing, or the thresher is off.
- ADDED: New in-game Diagnostics window for testers. Open it with the console command `rhmDiag` (or `rhmUI`). It floats on screen without pausing the game and shows live data for every harvester: crop, moisture, header and combine model, speed, engine load, flow (t/h), yield, losses, weeds, clogging, calibration and more. Use the buttons in its title bar: `[<]` `[>]` switch machine, `[REC]` auto-records snapshots, `[SNAP]` saves one snapshot right now, `[CLR]` clears the saved file, `[X]` closes it.
- ADDED: Everything is saved to a text file you can send to us: `Documents/My Games/FarmingSimulator2025/modSettings/FS25_RealisticHarvesting/rhm_diag_session.txt`. Just harvest as usual with `[REC]` on, then attach this file (and `log.txt`) to your report.
- FIXED: Sugar beet, potato and onion harvesters showed 0% engine load (the machine thought the header was folded or raised between rows).
- FIXED: Narrow headers (about 3 m, e.g. carrot harvesters) were not linked to a field, so their harvest was missing from the field statistics.
- FIXED: Windrow pickups (grass swath on forage harvesters) now count the area they drive over, so hectares, yield (t/ha) and field statistics work for them too.
- FIXED: The clog "pile" counter no longer fills up to the maximum during normal work without any real clogging.
- FIXED: A parked machine no longer shows old power/load numbers from its last work, and it no longer stays in the "active" list of the diagnostics window forever.
- FIXED: Reference yield (`yRef`) in diagnostics showed 0 instead of the real value.
- FIXED: A harmless font warning (`Character '8226' not found in texture font`) in the calibration tablet.

Changelog 1.6.5.2:
- ADDED: Realistic combine, forage, and root harvester clogging system (`RHM_CloggingSystem`) with progressive warning (`35%`), slip-clutch (`65%`), and hard-blockage (`100%`) states driven by sustained engine overload (`>=95%`), excess crop moisture, heavy weeds, mass surges, and poor calibration. Includes optional slip-clutch ground speed slowdown (`Clog Auto-Slowdown (>65%)`, default OFF), full-stop braking and intake cutoff at `100%` blockage, partial-clog power/loss penalties, in-cab feeder reverse (`RShift+B`), cutter reel/auger motion reversal (`rhm_Cutter`), on-foot manual clearing near the header (`RShift+C`) with a tablet-styled 9-slice HUD progress panel, optional ground pile drop, AI worker `Auto-Recover`, 6 global admin settings, mastered 2D mechanical audio feedback, `rhm.*` dashboard channels, public API accessors, and full localization across all 27 languages (606 keys per file).
- ADDED: Interactive custom-named profile save modal (`[SAVE PROFILE]` in `Shift+K`) styled with 9-slice `rhm_atlas.dds` components, keyboard input, and one-click contextual quick tags (`+ Dry`, `+ Wet`, `+ Combine`, `+ Field`, `+ Load`).
- IMPROVED: High-moisture calibration relief allowing harvesters tuned into the moisture-adapted Green Zone to suppress up to `92%` of excess moisture loss and avoid moisture clogging up to `+10%` above the crop's equilibrium moisture threshold while preserving realistic wet-biomass engine load.
- FIXED: Live HUD crop loss now reports `0.0%` whenever no crop is actively flowing through the combine, preventing stale or uncalibrated idle readings when switching crops while preserving static `PREDICTED LOSS` in the calibration terminal.
- FIXED: Per-crop moisture thresholds are now queried dynamically from active external moisture providers (when present) and built-in diurnal moisture simulation is anchored to each crop's equilibrium moisture limit, eliminating false wet-crop penalties on dry oilseeds (e.g. canola) and removing dry-scaling distortion on external field moisture readings.
- FIXED: Speed limiter locking at 2–3 km/h when external modifiers report depressed limits at startup or low RPM (`genuineSpeedLimit` and cached header working speed protection), and stabilized low-speed harvesting on 4x maps via pixel-pitch-scaled sampling windows, drum-matched speed inertia, and gradual underload timer decay.
- FIXED: Registered `Dashboard.registerDashboardXMLPaths` value types as a valid array table (`RHM_DASHBOARD_XML_NAMES`), guarded `motorObj`, `cutX`/`cutZ`, and `settingsDirtyFlag` numerical validation, and cleaned up `roundedOverlay` deletion in `RHMDraggableHUD:delete()`.
- ADDED: Runtime integrity verification for core internal physics and HUD functions that logs a diagnostic warning and notifies players via native in-game dialog (`InfoDialog`) if an external script modifies RHM internals outside `RHM_Api` (localized across all 27 languages, 604 keys per file).
- IMPROVED: Updated integration links in `README.md`.

Changelog 1.6.5.1-Beta-2:
- ADDED: 13 bindable vehicle input actions for external hardware control and virtual button boxes: instant Tier 4 auto-calibration (`RHM_APPLY_AUTO_CALIB`), and stepping adjustments (`±5%`) for rotor speed, concave clearance, cleaning fan speed, upper sieve, lower sieve, and target engine load with full multiplayer synchronization and on-screen feedback.
- ADDED: Engine load telemetry export via native `getMotorLoadPercentage` override, reflecting real-time RHM threshing load (`0.0–1.0`) on in-cab dashboard gauges and external telemetry bridge widgets.
- IMPROVED: Removed legacy `AUTO`/`MANUAL` mode dichotomy and background auto-switch flags; player calibration is always fully manual, while `[AI AUTO-CALIB]` functions as an explicit one-shot optimization for Tier 4 harvesters.
- IMPROVED: AI helper calibration on takeover: hired workers of all electronic tiers (Tiers 1–4) immediately set harvester parameters according to their tier tolerance (Tier 4: optimal 0%, Tier 3: ±4%, Tier 2: ±10%, Tier 1: ±18%), eliminating grain loss caused by uncalibrated settings.
- IMPROVED: Tier 4 continuous auto-trim (`updateAutoTrim`) operates on a lightweight 2.5-second interval with dynamic proportional step convergence, minimizing CPU overhead while smoothly tracking live field moisture shifts.
- OPTIMIZED: Converted calibration tablet chassis texture (`textures/tablet_frame.dds`) from uncompressed 32-bit RAW to standard 1024x1024 BC3 (DXT5) with complete 10-level mipmaps, eliminating engine performance warnings and reducing asset footprint.
- LOCALIZATION: Added complete localized strings for all 13 external control actions across all 27 supported languages (560 keys per file, UTF-8 without BOM).

Changelog 1.6.5.1-Beta-1:
- ADDED: Redesigned Combine Calibration Terminal (Right Shift + K) with high-resolution tablet frame, radial telemetry gauges, rounded controls, and unified hover states across all buttons, tabs, sliders, and profile rows.
- ADDED: Saved crop configurations manager (`PROFILES` tab) allowing players to save, browse, delete, and explicitly load calibration presets (`profiles.xml`) with multiplayer synchronization.
- IMPROVED: Smooth sub-pixel slider dragging with 1% resolution while preserving physical unit step increments (`RPM`, `mm`, `%`) on `[-]` and `[+]` buttons.
- IMPROVED: Smooth delta-based window dragging across the calibration tablet surface with pixel-snapped alignment and magnetic docking.
- FIXED: Automatic settings tuning when manually cycling crops in the calibration terminal; combine settings now change only via manual adjustment, `[LOAD PRESET]`, `[AI AUTO-CALIB]` (Tier 4), or when an AI worker is actively driving.
- FIXED: Yield Monitor HUD overlapping with the F1 input help menu upon initial savegame load before toggling F1.

Changelog 1.6.5.0:
- ADDED: Public API wear provider (`RHM_Api.registerWearProvider`, `RHM_Api.getWearProviderValue`): a mechanical wear mod can supply the thresher wear loss already removed from the yield, the live engine power including tuning and power losses, and the extra processing power drawn by worn parts. Without a registered provider, nothing changes.
- ADDED: Integration with Realistic Mechanical Systems (version 1.0.0.0-beta.1 or higher): when both mods are active, the wear of the threshing parts sets the thresher wear loss, the engine power follows the mechanical condition of the engine, and worn knives and shear bar draw extra processing power.
- FIXED: Power breakdown (`getPowerBreakdown`, `getForagePowerBreakdown`) left frozen in Arcade engine mode, the telemetry now being stored before the Arcade engine load bypass.
- FIXED: `rhmResetHUD` and `rhmResetSettings` console commands pinning the HUD at its current spot instead of returning it to automatic docking under the F1 help.
- FIXED: HUD row divider disappearing when the F1 help opens or closes, the HUD dividers now being one pixel thick like the game HUD separators.
- IMPROVED: HUD background in the game HUD background color, matching the F1 help.
- IMPROVED: HUD cells laid out like the game combine box: icon after a fixed padding, values, units, sub-texts and badges centred in the column after it, spacings in pixels on every screen ratio.
- IMPROVED: Lua lines over 200 characters wrapped.

Changelog 1.6.4.3:
- FIXED: Involuntary work mode activation (thresher engage, header lower and spin) during road transit and automated waypoint transport with folded cutting implements attached.
- FIXED: Fatal runtime arithmetic error (`attempt to perform arithmetic on nil value`) during active cutting with lowered header on custom and edited harvester configurations.
- IMPROVED: Streamlined logging telemetry by eliminating repetitive audio sample initialization notices during vehicle store customization previews and condensing savegame restoration messages into compact summaries.
- IMPROVED: Header status verification now enforces strict foldable implement transport configuration checks and respects transport lock joints, preventing false active cutting states during non-field transit.
- IMPROVED: Engine power evaluation dynamically queries active vehicle motor peak power, motor power multipliers, and powertrain configurations, ensuring engine load and speed governing automatically adapt to custom engine tuning and vehicle power upgrades.
- IMPROVED: Physical crop losses (speed overload, calibration deviation, slope, moisture) are now scaled directly at the grain tank intake, eliminating post-harvest fill level deductions, preventing counter jitter, and ensuring harvesters fill cleanly to 100% capacity without false premature full-tank stops.
- IMPROVED: Speed regulation governor minimum operating threshold lowered to 1.8 km/h with adaptive approach speeds (3.5 km/h for engines < 160 HP) and proportional deadzone scaling, allowing compact and vintage harvesters to maintain stable, overload-free operation and smooth acceleration to target engine load in dense high-yielding crops.

Changelog 1.6.4.2:
- FIXED: Resolved harvesting telemetry stall where engine load, crop throughput, and speed governing remained at zero during manual driving while functioning under automated helpers.
- IMPROVED: Header lowering detection now prioritizes the cutting implement's native GIANTS Engine 10 lowering status (`cutter:getIsLowered(true)`) and safe joint descriptor validation (`allowsLowering` / `isDefaultLowered`), preventing false disengagement on headers with rigid mounts or custom attacher joint controllers.

Changelog 1.6.4.1:
- FIXED: Harvester calibration terminal (Shift+K) vehicle switching desynchronization, preventing previous machine profile and electronics tier from persisting when switching between combines and carriers.
- FIXED: Header and cutter implement selection hotkey responsiveness on modular carrier harvesters, ensuring calibration terminal, HUD toggle, and harvest diary open reliably regardless of whether the carrier or attached implement is selected in the tool chain.
- FIXED: Live harvest telemetry, speed regulation, and header lowering detection on modular multi-vehicle and gantry harvesting platforms where cutters are mounted to the motorized carrier rather than the threshing module directly.
- IMPROVED: Unified conventional grain combine threshing classification into a robust, standardized grain processing model, eliminating XML animation node parsing warnings and standardizing power balance and separator drag.
- IMPROVED: Yield Monitor HUD Cell 7 and compact Cell 4 expanded with 3-way click-to-cycle modes (`AREA` <-> `WORK RATE [LIVE]` <-> `WORK RATE [AVG]`), enabling seamless switching between instantaneous cutting throughput and cumulative session average field work rate.
- ADDED: Cumulative session average work rate (`ha/h`, `ac/h`) display in Trip statistics and public API method `RHM_Api.getAverageHectaresPerHour(vehicle)` for cross-mod parity with in-cab field terminals.

Changelog 1.6.4.0:
- ADDED: Authentic GIANTS Engine 10 combine classification engine detecting straw walker, axial rotor, hybrid APS, forage harvester, root harvester, and specialty harvesters.
- ADDED: Real-time Threshing System Indicator badge in Combine Calibration terminal (Shift+K) displaying active threshing mechanism.
- ADDED: Public integration API method `RHM_Api.getThreshingType(vehicle)` for external vehicle introspection.
- IMPROVED: Converted header/cutter connection handling into a native GIANTS Engine 10 specialization (`rhm_Cutter`), eliminating fragile engine hooks and ensuring rock-solid attachment lifecycle.
- IMPROVED: Differentiated power balance and driveline tare drag across straw walker, axial rotor, hybrid APS, forage, and root harvesters.
- IMPROVED: Nonlinear moisture processing resistance and grain separation loss curves calibrated specifically for combine threshing mechanisms (walker straw-mat clumping vs. rotary continuous flow).
- IMPROVED: Symmetrical lockstep synchronization between concave clearance and feeder house parameters across client UI sliders, physics engine, and multiplayer network events.
- IMPROVED: Real-time high-frequency network stream replication for harvester fuel burn, speed, load, concave clearance, and comprehensive 5-factor loss breakdown on multiplayer servers.
- IMPROVED: Streamlined Yield Monitor HUD docking hooks with centralized idempotent guards, preventing duplicate render cycles and layout desyncs.
- FIXED: Harvest History Analytics frame lifecycle refresh rate (250ms cadence) with automated reset handlers on frame open and close.
- FIXED: Trip telemetry throughput indicator displaying simultaneous session average and instantaneous real-time tons per hour.
- FIXED: Dedicated server admin permission detection verifying server admin rights.
- FIXED: Prevented engine bitwise flag crash during vehicle dirty flag raising with numerical type validation.

Changelog 1.6.3.2:
- FIXED: Automated field worker and path-following helper telemetry on dedicated servers, resolving an issue where headless worker routines and engine bitwise stream handling prevented live telemetry replication and speed governing on multiplayer clients.
- FIXED: Continuous network state replication from dedicated servers to clients using native GIANTS bitwise operations, ensuring real-time engine load, crop loss, throughput, yield, and recommended speed update seamlessly on client HUDs.
- FIXED: Headland turn speed governing and attacher joint height evaluation, prioritizing feeder house hydraulics over unfolded header states to guarantee harvesters accelerate smoothly to normal headland maneuvering speeds when lifting the header.
- FIXED: Automated field helper and path-following worker synchronization when separate header start is enabled, ensuring attached headers stop and start synchronously with the combine during helper operations while preserving independent manual control for players.
- FIXED: Live driver handover and hot helper takeover on the move, preventing load calculation resets, 0% telemetry lockouts, and unconstrained motor speed limits when automated helpers engage during active harvesting.
- FIXED: Combine thresher auto-engagement when automated helpers initiate fieldwork with a running header, preventing silent grain throughput into the hopper with an unpowered separator.
- FIXED: Reverser and deceleration velocity guard, preventing service braking and forward pedal release from falsely triggering reverse gear detection and clearing active harvest telemetry.
- FIXED: Dedicated server client speed enforcement and disengagement grace period, maintaining governed cruise speed limits during transient maneuvers while releasing limits instantly when raised on headlands.
- FIXED: Dedicated server and single-player savegame persistence reliability with native GIANTS XML serialization, save-cycle debouncing, and robust multiplayer client state synchronization.

Changelog 1.6.3.1:
- FIXED: AI helper speed controller deadlock where combines remained locked at minimum crawl speed after recovering from acute engine or grain overload.
- FIXED: Erroneous neighbor field attribution during headland maneuvers caused by chassis swing-out and cleaning shoe grain flushing.
- FIXED: Erroneous field clustering across distant parcels on large maps; fields now strictly require physical contiguous plowed ground to merge.
- FIXED: Field statistics recovery from season history ensuring unclustered fields retain authentic harvested area, volume, and yield.
- FIXED: Crop volume breakdown persistence in field records.

Changelog 1.6.3.0:
- FIXED: Multiplayer calibration now confirms the applied settings and active crop status to the requesting player; host AUTO changes also reach other players.
- FIXED: AUTO calibration announces success only after the server applies it, and does not calibrate another crop if the crop changes during the request.
- FIXED: Multiplayer hillside, wear and straw chopper hints now use the current machine conditions.
- FIXED: Multiplayer fleet records now show the current harvesting activity and retain the last measured yield when harvesting stops.
- FIXED: Multiplayer pickup calibration now uses the harvested crop and pickup context received from the server.
- FIXED: Multiplayer harvesting speed limits now respect a lower limit imposed by the game or other equipment.
- FIXED: Server simulation settings can only be changed by a multiplayer administrator; other players can reset their own preferences without altering the shared simulation options.
- FIXED: Joining or rejoining a multiplayer server now restores its saved simulation options instead of displaying local defaults.
- FIXED: Changing a multiplayer simulation option no longer restores other options to older values.
- FIXED: Saving a calibration preset in multiplayer no longer reapplies older machine settings.
- FIXED: Hired workers can now use saved crop presets from players in their farm on multiplayer servers, while preserving player-calibrated settings and respecting disabled helper tuning.
- FIXED: Returned and removed temporary machines are cleared from multiplayer fleet records without requiring the host to open the Fleet menu.
- ADDED: Multi-tier crop filtering in Combine Calibration tablet (Shift+K) intersecting active cargo bunker fill types and attached cutter fruit types (e.g. corn headers display only maize and sunflower, grain headers display only cereals/oilseeds, and single-crop root harvesters display only their allowed crop).
- IMPROVED: Authentic pod vegetable harvester classification (Oxbo EPD540E, BP2140E) featuring dedicated 3-slider vegetable calibration (cleaner fan, cleaning beaters, intake feeder) with pea and bean presets.
- FIXED: Separated grape and olive calibration profiles, ensuring grape harvesters display strictly grape and olive harvesters display strictly olive.
- FIXED: Cotton harvester vehicle type preservation in GIANTS Engine 10, ensuring machines (John Deere CP690, Case IH Module Express 635) load seamlessly on maps and in the store without prerequisite validation deletion.
- FIXED: Strict non-combine equipment filtering excluding cutting balers, mobile pelletizers, and standalone balers from store packages, PTO power drag, motor throttling, and HUD displays.
- ADDED: Global Shift+J Harvest Menu availability across all vehicles and on-foot player contexts with dynamic combine trip tab filtering.
- IMPROVED: Working cruise speed stabilization across tramlines, sprayer tracks, and unseeded gaps, paired with continuous frame-level hydrostatic motor speed ramping.
- FIXED: Live trip mass scale normalization in Field History cards ensuring harvested mass displays accurately in kilograms and tons.
- FIXED: Resolved nil vehicle reference in Combine Calibration GUI (Shift+K) wear loss calculation.
- FIXED: Header attachment loop iteration order in combine start threshing logic ensuring reliable implement engagement.
- FIXED: Quick trip reset on multiplayer clients now waits for server confirmation before clearing the counter and showing success.
- IMPROVED: Decoupled ground speed overload losses from total crop loss metrics for transparent in-cab telemetry.
- OPTIMIZED: Centralized crop bulk density and active farm ID resolution across all UI frames and telemetry systems.
- FIXED: Full support for cotton harvesters (John Deere CP690, CS770, Case IH Module Express 635) restored by disambiguating onboard baler/wrapper mechanisms from standalone balers.
- ADDED: Real multiplayer player nickname resolution in Fleet overview OPERATOR card displaying active in-cab driver names.
- ADDED: In-cab Yield Monitor HUD display mode (8 cells across 2 rows) featuring live mass flow rate (kg/s, lbs/s, bu/min), session average yield, field completion percentage, and clean mass odometer.
- ADDED: Customizable HUD Display Mode setting in pause menu (Compact 4-cell vs. Yield Monitor 8-cell) with seamless live layout resizing, dynamic F1 menu docking, and magnetic snap rescaling.
- IMPROVED: Interactive click-to-cycle metrics across all HUD cells with two-row cursor routing and graceful muted indicators when specific telemetry sensors are turned off.
- ADDED: Harvester diesel fuel consumption tracking with live trip and field efficiency metrics (L, L/ha, L/t).
- IMPROVED: Segregated calibration/settings losses from ground speed overload in loss breakdown scorecard.
- ADDED: Seasonal crop totals summary widget in harvest records.
- ADDED: Field harvesting progress percentage with completion status badges.
- ADDED: Comprehensive field financial intelligence (gross revenue, fuel expense, net operating margin).
- ADDED: Smart merged fields and clustering system with continuous harvesting and AI course contour recognition.
- ADDED: Intelligent onboarding tutorial hints for active crop calibration verification, weed canopy resistance, hillside slope losses, and cutterbar wear.
- IMPROVED: Centralized high-contrast UI color theme matching native vibrant game colors across all fullscreen menus.
- IMPROVED: Optimized field statistics table column layout preventing header and currency text truncation.
- ADDED: Interactive filter bar for Farm Fields (All / Owned / Contracts) with dedicated category metric aggregation.
- FIXED: Machine telemetry isolation preventing identical harvester models from sharing or duplicating trip odometers and field statistics.
- FIXED: Mini HUD telemetry display smoothing buffer leak when switching from an active harvester to a stationary vehicle.
- OPTIMIZED: Multi-harvester performance and framerate stability via throttled weed density map sampling and spatial caching.
- FIXED: Spatial field detection eliminating false field aliasing on bought non-field farmlands.
- IMPROVED: Farm Fields season navigation preserving active season title in header and immediately accounting for in-progress fields.
- ADDED: Selectable HUD typography layouts in pause menu (OEM Modern Inline vs. Precision Card Header Top) with automatic dynamic text scaling preventing overflow across all languages.
- FIXED: Harvester trip odometer and active field statistics persistence across game save/load by anchoring machine keys to permanent engine vehicle unique IDs.
- FIXED: Harvest session timer 1:1 real-time progression and 100% grain volume capture by buffering discrete cutter area pulses and eliminating dropped yield events.
- IMPROVED: Disambiguated harvest duration formatting across field statistics cards (adaptive MM:SS min vs HH:MM:SS).
- FIXED: Seasonal field accounting accurately differentiating contract missions from farm-owned land.
- FIXED: Dedicated server real-time HUD telemetry replication by replacing undefined bitwise calls with native bit32.band network streams.
- FIXED: Forage harvester header engagement and telemetry calculation by traversing attached implements and guarding against missing combine specifications.
- FIXED: Savegame XML boolean serialization in combine save routine preventing nil argument crashes during vehicle configuration reloads.
- FIXED: Non-harvester processing units and balers incorrectly receiving combine harvester specialization and in-cab HUD displays.
- FIXED: Multiplayer engine load, horsepower, throughput and yield readouts now use the values received from the server.
- FIXED: Dedicated server persistence by hooking FSCareerMissionInfo save routine ensuring realisticHarvestingData.xml is written on server autosaves and shutdown.
- FIXED: Joining multiplayer players now receive all retained harvest records, machine counters and seasonal crop and loss totals.
- FIXED: Dedicated server remote player detection in trip tracker ensuring master field odometers and live telemetry stream continuously.
- FIXED: Multiplayer client mini-HUD trip indicators (average yield, area, mass, time) and Shift+J Job Counter telemetry replication.
- FIXED: Text scaling in field statistics and trip counter menus preventing field numbers from becoming invisible.
- FIXED: Live weed sensor detection across all crops, corn headers, and forage harvesters by sampling authentic terrain density map layers and removing non-existent API calls.
- FIXED: Over-aggressive field clustering across roads and distant parcels by enforcing strict adjacent boundary contact and physical plowing verification.
- FIXED: Fields menu overview area card labels and restored active season field visibility for newly purchased and in-progress fields.
- FIXED: Harvest counters and resets remain specific to each machine when several harvesters share the same model in multiplayer, including counters read by other mods.
- FIXED: Fleet menu operating hours metric accurately reflecting cumulative harvester field work time instead of base game engine run hours.
- FIXED: Dedicated server field trip reset allowing players to reset active odometers via GUI button and in-cab keybind with synchronized machine clearing.
- FIXED: Resetting a harvest counter now archives its session before clearing it, including resets from the harvest menu while on foot.
- FIXED: Native vehicle savegame XML odometer persistence and connecting client stream synchronization ensuring active harvester trip telemetry survives server rejoins.
- FIXED: Multiplayer field, fleet and seasonal statistics now update during harvesting; completed sessions and merged fields stay consistent across clients.
- FIXED: Property name parity in trip telemetry merging eliminating zeroed field progress, false 100% loss rates, and double-counted harvest volumes.

Changelog 1.6.2.0:
- ADDED: Interactive in-cab mouse cursor mode toggled via Middle Mouse Button (MMB) with camera rotation suspension, allowing direct HUD repositioning and cell metric cycling.
- IMPROVED: Seamless HUD interaction while the calibration tablet (Shift+K) is open, enabling direct HUD dragging and metric selection without closing the menu.
- IMPROVED: Added explicit F1 Controls Help text and visibility registration for in-cab combine actions (Combine Settings Menu, HUD toggle, Harvest Records, Mouse Cursor).
- FIXED: Resolved text-icon collisions and cramped sub-tab button borders across fullscreen GUI menus for longer localizations (Spanish, French, Italian, Portuguese).
- IMPROVED: Enhanced menu button geometry and added automatic font size scaling in terminal controls to prevent localized text overflow.
- ADDED: Unified single-texture atlas (rhm_atlas) consolidating all scattered HUD, UI, and tab icons into an optimized 1024x1024 DXT5 texture with full 9-level mipmaps.
- ADDED: Complete base game crop database physics presets (Sugarcane, Poplar, Beetroot, Green Bean) and calibration handbook entries across all 27 languages.
- IMPROVED: Standardized HUD icon bounding box scale, enlarged weed canopy icon (+42%), and optimized cell layout eliminating text overflow on double-digit values.
- FIXED: In-cab calibration terminal nil call crash on stationary combines by centralizing environmental context resolution into RHM_MoistureAdapter.
- IMPROVED: Hot-loop UI memory optimization eliminating GC micro-stuttering by caching calibration settings and panel rendering slices.
- FIXED: Potential nil dereference during rapid crop selector cycling and hardened multiplayer network vehicle synchronization.
- ADDED: Active rented (leased) and contract (mission) combine support in Fleet overview with localized status badges.
- ADDED: Automatic clean pruning of returned rental and completed contract combines without polluting the sold machine archive.
- ADDED: Dedicated live weed canopy density indicator on HUD with dynamic sampling across the entire cutterbar width.
- IMPROVED: Reorganized 4-column HUD telemetry layout (Cell 1: Load, Cell 2: Speed/Loss, Cell 3: Moisture/Weed, Cell 4: Field Metrics).
- IMPROVED: Unified unit localization across all HUD readouts, eliminating mixed Latin and Cyrillic unit strings.
- IMPROVED: Comprehensive agricultural terminology review across all 27 translations (disambiguating yield vs. throughput, natural driver status).
- FIXED: AI helper suffixes creating duplicate vehicle profiles in fleet statistics and savegames.
- FIXED: Missing translation string fallbacks in Field and Fleet GUI tables.
- ADDED: Independent simulation setting toggles in pause menu for Slope Losses and Weed Resistance.
- ADDED: Smart field trip odometer auto-reset controller with seamless merged fields protection (Smart, Crop Change Only, Manual).
- ADDED: Authentic agricultural on-board computer terminal warning chime (Deutz-Fahr iMonitor profile) replacing harsh piezo buzzer.
- ADDED: Precision single-pulse alert chime (0.30s) harmonized with rhythmic Smart Mode bursts (3 beeps followed by an 18s grace period).
- ADDED: Live 1-second GUI telemetry refresh loop for Fleet and Trip frames (updating speed, motor load, tank level, and active status in real time).
- IMPROVED: Environmental moisture simulation settings and HUD display now accessible universally without requiring external mods.
- IMPROVED: Mechanical wear power decoupling ensuring blunt cutter extra PTO drag is deactivated when wear losses are disabled.
- IMPROVED: Onboarding tutorial hints reliably enabled by default on initial profile setup.
- IMPROVED: Forage harvester and windrow pickup specific energy and volumetric intake bottleneck calibration (ASABE S497/EP496).
- IMPROVED: In-cab player detection during menu pause (using enterable state to reliably maintain Player operator status).
- IMPROVED: Engine running state recognition (accurately differentiating between idling motors and active threshing tools).
- IMPROVED: Farm Fields overview table (SmoothList) rendering and robust multi-strategy farmland ownership resolution.
- IMPROVED: AI Worker speed limiter logic separating controllable machine losses from ambient weather moisture.
- IMPROVED: Mini HUD typography baseline elevation and rank indicator clearance in compact view.
- FIXED: ESC Help Menu tab icons rendering black squares due to truncated 8-level mipmap chains (re-encoded full 9-level mipmaps).
- FIXED: In-cab calibration terminal Efficiency card display inversion (now rendering authentic 100% operating efficiency).
- FIXED: Stationary calibration slider oscillating and unwanted auto-trim adjustments while parked.
- FIXED: Continuous ambient field moisture retention preventing HUD display intermittently dropping to empty on stops.
- FIXED: Spatial field coordinate resolution eliminating false field assignments for parked machinery at the farm yard.
- FIXED: Field area double-counting bug on active harvest fields, capping progress accurately to 100.0%.
- FIXED: Machine trip odometer isolation preventing unharvested machines from inheriting active field records from other harvesters.
- FIXED: Harvester candidate discovery for forage harvesters, root crop harvesters, and specialized implements.
- FIXED: Field statistics session duration and accumulator arithmetic nil exception on active harvest ticks.
- FIXED: Savegame reload persistence for field trip counters and individual machine odometers across save/load cycles.
- FIXED: Multiplayer synchronization for field harvest statistics and active combine trips.

Changelog 1.6.1.0:
- ADDED: Fullscreen Harvest Records & Field Job Counter menu (Right Shift + J).
- ADDED: Live field-level yield, harvested area, clean crop volume, and financial loss metrics.
- ADDED: Loss root-cause diagnostic breakdown (Speed, Moisture/Dew, Wear, Slope) and Operator Scorecard.
- ADDED: Multi-combine fleet overview monitoring driver state, throughput, yield, and mechanical wear.
- ADDED: Multi-season historical harvest log archiving all completed fields and crop types.
- ADDED: Native diurnal crop moisture and ambient dew simulation with harmonic day/night cycles.
- ADDED: In-cockpit HUD mini-badge with live trip yield, loss %, and efficiency rank.
- ADDED: Quick in-cab field counter reset action by holding Right Shift + R.
- ADDED: Multi-stage power model for forage harvesters (feed rolls, chopping drum, accelerator).
- ADDED: Swath pickup header support with intake surge damping and windrow volume load.
- ADDED: Dedicated public integration API methods for fleet stats and field trip counters.
- IMPROVED: Authentic agricultural terminology overhaul ("Field Counter" / "Feldzähler") across all 27 languages.
- IMPROVED: Recalibrated crop specific energy and throughput curves based on DLG & ASABE standards.
- IMPROVED: Straw chopper power consumption model (extra 15-20% engine load when chopping vs swathing).
- IMPROVED: Architectural hardening, purging defensive pcalls and enforcing unambiguous API contracts.
- IMPROVED: Full dedicated server multiplayer network synchronization and farm-isolated XML savegame storage.
- FIXED: Fatal crash at 100% map loading caused by unsupported GUI XML color profile attributes.
- FIXED: Game freeze when opening menu and recursive event loop on trip reset.
- FIXED: Full 27-language localization parity (347 keys) and eliminated double-encoded mojibake in Asian/European languages.
- FIXED: Multi-combine cab focus and odometer isolation when harvesting different crops simultaneously.
- FIXED: Missing method 'getCurrentPage' error and vehicle discovery for hired AI helpers.
- FIXED: Stripped non-standard unicode emojis to guarantee clean rendering in GIANTS bitmap fonts.

Changelog 1.6.0.0:
- ADDED: Free-floating draggable mini HUD with magnetic dock snapping (LMB).
- ADDED: Grape and olive harvesters support with viticulture calibration controls.
- ADDED: Mechanical equipment wear losses for blunt cutterbar knives and threshing components.
- ADDED: Dedicated public integration API (RHM_Api) for external mod compatibility.
- ADDED: Audio preview test beep on overload buzzer volume slider adjustments.
- IMPROVED: Complete Arcade Mode overhaul (0% engine load, no speed limits, zero crop losses).
- IMPROVED: Smart overload buzzer pattern (3 beeps with interval pause) and 0%-100% volume slider.
- IMPROVED: Calibration tablet styling with ultra-slim bezels and glass edge refraction lighting.
- IMPROVED: Forage harvester rotary corn header power recalibration (20 HP/m) for realistic speed.
- IMPROVED: Mod archive size reduced from 2.5 MB to 1.0 MB.
- FIXED: HUD docking clearance beneath F1 menu with control groups and InputHelpPager.
- FIXED: Precision Farming gap elimination when F1 menu is hidden.
- FIXED: Imperial unit conversions for speed (mph) and productivity (ac/h) on mini HUD.
- FIXED: NEXAT modular carrier true horsepower resolution (1100 HP) and phantom load removal.
- FIXED: Silage maize crop bouncing between grain corn and chopped corn silage.
- FIXED: Network dirty flag crashes on complex machinery with >32 specializations.
- FIXED: Encoding artifacts and double-encoded strings across translation files.
- REMOVED: Center-screen blinking text overload warning and its settings toggle.
- REMOVED: Internal "RHM" acronym replaced with official title "Realistic Harvesting".

Changelog 1.5.4.1:
- FIXED: Full NEXAT Modular Carrier & NEXCO Harvester Support!
  * Corrected horsepower resolution for encrypted DLC machinery (resolves true 1100 HP).
  * Fixed phantom trailed harvester PTO load duplication on modular combines.
  * Restored responsive harvesting speed and realistic Arcade mode engine load reduction.
  * Fixed `Object.lua:187: invalid argument #2 to 'bor'` crash when network dirty flags are exhausted.
  * Fixed `rhm_Combine.lua:813: attempt to index nil with 'currentCrop'` and guaranteed combine settings initialization.
- IMPROVED: Public Integration API (`RHM_Api.lua`)!
  * Added `RHM_Api.getEnginePowerHp(vehicle)` returning rated engine horsepower with modular carrier traversal.

Changelog 1.5.4.0:
- FIXED: Resolved Mouse Drag & Camera Freezes under Left Mouse Button (LMB)!
  * Removed duplicate mission hooks that were simultaneously registered on both Mission00 and FSBaseMission.
  * Eliminates recursive mouse delta re-dispatching during tool adjustment and camera rotation.
- FIXED: Automatic Tutorial Onboarding Hints Triggering!
  * Fixed an issue where cascading hints failed to pop up automatically due to querying uninitialized variables.
  * Implemented robust combine cutter detection across attached and integrated cutters, real speed evaluation, and engine load monitoring.
- OPTIMIZED: Notification Overlay Performance & Memory Footprint!
  * Precalculated 9-slice panel UV vectors and single-pass text wrapping, reducing heap table allocations to zero in draw loops.
  * Cached input glyph element dimensions, eliminating frame-by-frame destruction and recreation of input glyphs.
  * Decoupled notification rendering from active combine presence, ensuring alerts always display reliably.

Changelog 1.5.3.0:
- NEW: In-Game Help Pages & Interactive Guide Overhaul!
  * Fully restructured all 9 In-game Help tutorial pages in the ESC menu (Overview, Engine Load, Crop Losses, Cutterbar & Header, Threshing Settings, Crop Profiles, Electronics Tiers, Moisture & Weather, Mod Compatibility).
  * Rewritten in clean, native GIANTS handbook style with structured bullet points, eliminating technical jargon, formulas, and visual clutter.
  * Complete, high-quality localization across 15 languages (EN, UK, DE, FR, PL, ES, IT, CZ, BR, PT, HU, RO, NL, TR, RU).
- NEW: Interactive On-Screen Notification Dialogs!
  * Added non-intrusive contextual notification banners for key harvesting events (first-time combine setup, overload warning, optimal tuning).
  * Styled with a sleek, dark rounded panel and integrated input glyphs; dismissible via Left Mouse Click (LMB) or configurable hotkey.
- NEW: Player Settings Protection from AI Helpers & Courseplay!
  * Added dedicated `aiHelperTuning` setting (Keep Player Settings / Always AI Tune / Disabled).
  * When set to 'Keep Player Settings', hired AI workers and Courseplay will never overwrite player-calibrated combine settings.
  * Calibration GUI (`Right Shift + K`) can now be opened while an AI worker or Courseplay is actively driving to inspect or tweak settings on the fly.
  * Automatically loads and respects player-saved crop profiles for hired workers.
- NEW: Smooth Hydrostatic Cruise Control & Crop Speed Memory!
  * Replaced abrupt speed steps with continuous exponential hydrostatic smoothing (`tau` filtering) for realistic acceleration and braking under load.
  * Hermite S-curve transit ramp eases feederhouse entry, preventing sudden stops when entering thick crop stands.
  * Per-crop harvesting speed memory (`cropHarvestingSpeeds`) remembers the optimal pace for each crop across headland turns.
  * Fixed speed limit oscillation and erratic jerking when reversing.
- NEW: In-Cabin Overload & High-Loss Audio Alarm!
  * Added electronic in-cabin warning buzzer triggering during critical engine overload (98%+) or excessive grain loss (> 4.0%).
  * Seamless audio propagation between 1st person cabin view and 3rd person exterior camera with intelligent volume balancing (+25% exterior boost).
  * Dedicated audio settings in ESC menu to toggle alarms and adjust master volume (50%–150%).
- IMPROVED: Hopper Ground Truth Crop Detection & Advanced Machine Classification!
  * Hopper fill level (> 50 L) now acts as authoritative ground truth for active crop selection, eliminating header boundary overlap errors and false resets.
  * Robust multi-map crop classification distinguishes grain legumes (`BEANS`, `FABABEAN`) from specialty root crops (`GREENBEAN`).
  * Non-grain crops (grapes, olives, weeds) are strictly excluded from standard combine harvesters.
  * Physical ASABE calibration models automatically generated for custom map grain legumes.
- IMPROVED: HUD Telemetry & Precision Farming Docking!
  * Dynamic mechanical stress row coloring (white -> yellow -> orange -> pulsing red critical alert).
  * Zero-gap magnetic docking underneath the Precision Farming yield display box, adapting to F1 Help menu visibility.
  * Added live target speed readout in the HUD telemetry capsule.
  * Added `Right Shift + H` quick toggle hotkey to show/hide the RHM HUD.
- FIXED: Interactive Control & HeadTracking Input Conflict Resolution!
  * Integrated dedicated compatibility mediator (`RHM_ModCompatibility`) for `FS25_interactiveControl` and `FS25_headTrackICextension`.
  * Suspends in-cab click point detection and fullscreen overlay capture while the RHM calibration GUI is active, preventing frozen mouse clicks.
  * Eliminated camera rotation and cursor lock issues with Courseplay and AutoDrive.
- FIXED: Savegame XML Schema Validation & Multi-Vehicle Persistence!
  * Fully registered `#isCalibrated` and `#calibratedCrops` within the GIANTS `savegame_vehicles` schema, eliminating `Path not registered` console errors in `vehicles.xml`.
  * Safe loading wrappers (`hasProperty` and `pcall`) prevent savegame corruption or crashes when updating existing careers.
- OPTIMIZED: Performance & Garbage Collector Overhead!
  * Replaced dynamic sliding-window tables in hot loops with fixed O(1) ring buffers, completely eliminating GC allocation spikes and micro-stutters during harvesting.
  * Enhanced dedicated server network stream synchronization for seamless multiplayer joining.

Changelog 1.5.2.0:
- NEW: Dynamic Map Crop Extraction & Localization! The combine calibration menu (`Right Shift + K`) now exclusively displays crops present on the active map, sorted alphabetically and localized in the player's language (`ft.title`). Hardcoded static crop lists have been completely removed.
- NEW: Instant Dynamic Physical Templates for Custom Map Crops! Any custom or modded crops introduced by a map are automatically classified by machine type (`grain`, `root`, `forage`, `cotton`) and assigned accurate physical separation and cleaning templates on the fly.
- NEW: Multi-Tier AI Worker & Courseplay Auto-Tuning! When an AI worker or Courseplay operates the combine, settings are automatically calibrated according to the installed RHM Electronics Tier:
  * Tier 1 (Standard): ±18% setting variance (simulates an inexperienced hired operator; higher loss and lower throughput).
  * Tier 2 (Sensor Kit): ±10% setting variance.
  * Tier 3 (Yield & Loss Monitor): ±4% setting variance.
  * Tier 4 (Opti-Harvest AI): 0% variance (flawless factory settings) plus live continuous dynamic micro-trimming during the cut.
  * Human drivers retain 100% manual control without any silent background changes.
- FIXED: Savegame Persistence for Active Combine Settings! Fixed an issue with GIANTS XMLFile reading where active slider values, chosen crop, and target engine load would reset on savegame reload. All settings are now permanently preserved across career saves.
- IMPROVED: Contract & Leasing Progression! Rented machinery on contracts correctly spawns in the baseline configuration (Tier 1), reinforcing economic motivation to invest in your own high-tier farm fleet.

Changelog 1.5.1.0:
- NEW: Physical Power-Balance Load Engine! Completely eradicated arbitrary static crop coefficients. Harvester engine load and speed regulation are now calculated through a true physical power-balance equation: P_total = P_base + P_header(v) + P_process.
  * P_base: Mechanical driveline, straw chopper & threshing idle resistance (~10% of engine power).
  * P_header(v): Dynamically queries PTO requirements directly from the attached header's spec_powerConsumer or store XML, scaling with ground speed. Over-sized headers naturally drag underpowered combines down to realistic field speeds.
  * P_process: Crop processing power derived from specific processing energy (HP per t/h) based on physical crop traits (standing whole-crop forage chopping, direct grass, grain with straw, oilseeds, pulses, corn cobs, roots, and cotton).
- NEW: 100% Dynamic Physics-Based Crop Settings! Replaced static hardcoded templates with an ASABE & FS25-compliant physical calculation engine. All crops (vanilla and modded) dynamically calculate optimal fan, rotor, sieves, and feeder values based on bulk density and seed geometry.
- NEW: Live Environmental Adjustments! Combine calibration pins dynamically shift based on real-time field moisture and yield conditions.
- NEW: Electronics Tier Rebalance & Factory Variance! All newly purchased combines now arrive with realistic factory mechanical tolerances (~50% ± 8% per parameter) instead of flat identical numbers.
- NEW: Strict MANUAL Mode for Tiers 1, 2, and 3: Combines operate purely manually; auto-switch and optimal presets are completely blocked. Players must manually tune sliders or save custom profiles.
- NEW: Interactive Opti-Harvest AI (Tier 4) Auto-Calibration: Harvesters no longer silently auto-tune settings behind the scenes. Operators harvest a few meters into a field to gather telemetry, then press AUTO in the Shift+K menu to run AI calibration tailored to live field moisture and yield, activating continuous dynamic auto-trimming.
- FIXED: Multiplayer & Dedicated Server crop selection in Shift+K menu: added bidirectional network event synchronization (`CROP`), preventing selected crops from reverting to "NONE" / "no crop".
- FIXED: Resolved camera rotation and zoom locking issues when opening/closing menus or activating HUD cursor (RMB).
- FIXED: Cleanly reset global text rendering states after drawing draggable HUD to prevent leaking state to the base game HUD.
- FIXED: FS25 compatibility issues with deprecated `g_currentMission.controlledVehicle` API
- FIXED: Added multiple fallback methods for vehicle detection in FS25
- FIXED: Added nil safety checks for critical game managers (g_fruitTypeManager, g_fillTypeManager, g_storeManager)
- FIXED: Enhanced error handling in network synchronization and event processing
- IMPROVED: Better string validation before pattern matching operations
- IMPROVED: Optimized vehicle hierarchy search with cache validation
- IMPROVED: Enhanced memory initialization with proper error handling
- FIXED: Added safety checks for combine spec components during load calculation
- FIXED: Grain tank loss deduction now dynamically resolves the active harvesting fillUnitIndex instead of hardcoded 1, ensuring losses properly deduct grain on vehicles where fuel or DEF occupies fillUnit 1
- FIXED: Hand-held tool package and passive harvesters (without spec_turnOnVehicle) are no longer blocked from harvesting root crops by the thresher-on check

Changelog 1.5.0.0:
- NEW: "Moisture System" Mod Integration! Added dynamic engine load penalties and increased crop losses when harvesting in damp conditions.
- NEW: Real-time moisture percentage readout integrated into the draggable HUD.
- NEW: Added a new setting to toggle Moisture System integration on/off.
- IMPROVED: "Target Engine Load" Auto-Pilot: Implemented a 2% deadzone to prevent micro-oscillations and deliver a much smoother cruise-control experience across varying crop densities.
- IMPROVED: Calibration GUI: "Target Engine Load" now features a dynamic color-coded progress bar (Green/Yellow/Red) for better visual feedback instead of plain text.
- FIXED: Moisture HUD indicator freezing at its last value instead of resetting to 0% when the combine stops harvesting or reverses.
- FIXED: "Target Engine Load" incorrectly showing as "auto" in the calibration menu.
- NEW: Added diagnostic console command `rhm_inspect` to view real-time harvester performance data in the console and log.txt.
- IMPROVED: Complete overhaul of crop coefficients using a name-based lookup system for higher precision.
- IMPROVED: Distinct separation between Grain Corn and Silage Corn coefficients for realistic harvesting speeds.
- IMPROVED: Balanced Grass and Hay harvesting coefficients for both direct cut and pickup methods.
- IMPROVED: Refined Pickup load multiplier (from 0.25 to 0.45) for grain windrows to provide more realistic engine resistance.
- NEW: Universal "Forage Safety Net" to ensure realistic loads for non-standard or modded crops processed by forage harvesters.
- FIXED: Resolved an issue where forage harvester cutters were not detected correctly due to case-sensitivity in category names.

Changelog 1.4.3.0:
- NEW: Purchasing System! Added functionality to purchase advanced combine calibration settings, adding a new layer of career progression.
- NEW: Completely redesigned the interactive Combine Calibration GUI with new culture selection, interaction improvements, and additional information tabs.
- NEW: Improved draggable HUD displaying harvester performance, including graphical meters for yield and engine load.
- NEW: Added 7 detailed pages to the in-game Help Menu covering all mod mechanics, with unique custom icons and localization for 11 languages.
- NEW: "Crop Loss" translation page added and refined mod descriptions across all supported languages.
- IMPROVED: Revised the core logic of speed dependence on engine load: minimum crop losses now legitimately start at 80% load instead of 100%.
- IMPROVED: Forage harvester load factor is now fully dynamic based on crop density and cutter width.
- IMPROVED: Refactored settings injection mechanism to use safe class-level engine hooks (`InGameMenuSettingsFrame.onFrameOpen`) for maximum compatibility with DLCs (Vredo Pack, Precision Farming, etc.).
- IMPROVED: Global Namespace Refactoring: All internal classes and files were renamed with the `RHM_` prefix to prevent collisions with other third-party mods.
- IMPROVED: Completely rebuilt the mod's debugging architecture. All debug outputs are now strictly gated behind the game's `-devWarnings` flag, keeping the user's `log.txt` perfectly clean by default.
- FIXED: Resolved a critical UI conflict where DLC settings disappeared from the game menu when Realistic Harvesting was active.
- FIXED: Corrected filename capitalization in `main.lua` (`RHM_Combine`, `RHM_Renderer`), resolving the infamous 55% loading screen freeze.
- FIXED: Resolved a bug where changes in the settings menu were not saved correctly or synced to the server due to an invalid callback signature.
- FIXED: Eliminated massive console spam (60 logs per second) caused by "Crop Loss Applied" during harvesting in developer mode.
- FIXED: Corrected XML syntax errors (`<paragraph>` tags) in `modDesc.xml` to ensure the Help Menu text renders perfectly without engine warnings.
- IMPROVED: Optimized the UI layout to use the standard `gameSettingsLayout` for consistent menu positioning.
- IMPROVED: Removed the redundant "Reset" button (X) from the footer as it was causing layout instability with other mods.

Changelog 1.4.2.0:
- FIXED: Maximum harvesting speed is strictly limited by the base game's header capabilities, preventing root crop harvesters from exceeding realistic speeds.
- FIXED: Addressed network desynchronization issues on dedicated servers where client settings could override server defaults.
- FIXED: Resolved an infinite recursion crash related to saving combine settings on multiplayer servers.
- FIXED: Corrected a memory leak in the engine load and productivity calculation buffers.
- FIXED: Prevented non-admin users from occasionally gaining temporary access to Server Settings.
- IMPROVED: Onion and Carrot throughput factors re-calibrated for more accurate engine load calculations.
- IMPROVED: Removed unnecessary debug output from server synchronization logs to keep console clean.
- FIXED: Server-side settings becoming unlocked for non-admin clients upon reopening the menu.
- FIXED: Menu 'window_grass' localization issue for Grass harvesting.
- IMPROVED: Removed spammy debug logs from engine load calculations.
- IMPROVED: Centralized debug log configuration (RHM_Debug.lua).
- ADDED: Spanish localization for all mod features and menus.
- NEW: Added setting to disable "High Load" HUD warnings.
- IMPROVED: Internal logic cleanup for warning system.
- FIXED: Complete overhaul of Yield Calculation math to perfectly synchronize with Precision Farming HUD and custom map scales.
- FIXED: Forage harvesters (Silage) showing 10x lower yield due to engine volume bugs.
- FIXED: Mathematical desyncs when grain enters the bunker asynchronously from the header cut.
- NEW: Combine settings physics separated into two independent categories: Efficiency (affects processing speed) and Crop Loss (affects wasted grain).
- NEW: Settings Menu HUD redesigned to always display both Speed and Loss impacts simultaneously.
- NEW: Added 'Overload Shield' mechanics - ideal settings now protect against sudden crop density spikes.
- FIXED: Critical bug where perfect combine settings could inadvertently reduce speed to vanilla limits.
- FIXED: Combine failing to accelerate properly when settings were improved mid-harvest.
- FIXED: Resolved duplicate registration of savegame XML paths causing server log errors and settings reset.
- IMPROVED: Forage Harvester throughput calibrated to real-world data (coefficient adjusted from 0.150 to 0.051).
- NEW: Added universal Pickup/Swath header detection with lower engine load multiplier (0.75x).
- NEW: Added automatic fallback mapping for '_WINDROW' and 'CUT_' fillTypes to their base crops.
- IMPROVED: Precision calibration of crop factors and densities based on real-world yield targets (bu/hr).
- NEW: Every crop now uses individual technical presets derived from real-world manuals (20+ crops fine-tuned).
- IMPROVED: Forage harvester logic simplified with a universal 0.75x multiplier.
- IMPROVED: Pickup multiplier refined to 0.35x for balanced windrow harvesting.
- FIXED: Combines no longer accelerate past vanilla working speeds when header is idle (no crop).
- FIXED: Removed initial speed limit jump when lowering the header.
- IMPROVED: Robust detection system for forage harvesters and headers.
- IMPROVED: Speed limit strictly capped at vanilla game limits (removed artificial 1.5x bonus).
- IMPROVED: Recalibrated crop factors for Oat (+25%), Maize (-50%), Soybean (-20%), and Cotton (2x).
- IMPROVED: Significant load reduction for root crops (Potato, Carrot, Parsnip, Onion).
- FIXED: Speed limit "reset loop" at 9.9 km/h during continuous harvesting.
- FIXED: Broadened root crop pickup exception to ensure realistic load for Onion and Carrot.
- ADDED: Support for ONION_DIRTY and MEADOW fill types.

Changelog 1.4.1.0:
- FIXED: Game crash ("attempt to call missing method 'getIsControlled'") when using equipment from DLC packs (e.g. Highland DLC NH 8040 with Holaras tools). Added safe nil check for the method.
- FIXED: Courseplay second combine getting stuck at 10 km/h. Removed incorrect movingDirection check from getSpeedLimit() and added guard so Courseplay speed limit only applies when cutter is actually working.
- FIXED: AUTO mode settings resetting to 50 on dedicated servers. AUTO mode now registers as pending if crop not yet detected and applies automatically on first harvest.
- FIXED: Combine Settings menu (RShift+K) not opening and closing immediately when using NEXAT modular system.
- FIXED: Potential game crash with missing 'getAIFieldWorkerIsTurning' method on custom vehicles.

Changelog 1.4.0.0:
- NEW: Added compatibility with "HUD Hider" mods (HUD aligns with game visibility).
- FIXED: Productivity (T/h) calculation bug causing sudden jumps.
- FIXED: GUI closing unexpectedly during gameplay.
- NEW: Interactive Combine Settings & Calibration Menu (RShift + K).
- NEW: Manual Control Mode - Adjust Fan, Rotor, Sieves, and Feeder.
- NEW: Incorrect settings cause additional Crop Loss (displayed in GUI).
- NEW: Profile System - Save/Load custom settings for each crop.
- NEW: New crops start with neutral (50%) settings, requiring calibration.
- NEW: Crop Loss display now shows +/- signs (- for losses, + for bonuses, 0 for optimal).
- NEW: Manual adjustment buttons (+/-) always visible in Calibration GUI for easier tuning.
- FIXED: Camera rotation properly blocked when cursor is active (HUD drag/GUI interaction).
- FIXED: HUD resetting to off-screen positions. Added auto-fix and reset command.
- IMPROVED: Input blocking now uses proper camera.isRotatable method.
- IMPROVED: GUI hint text repositioned to prevent overlap with buttons.
- NEW: AUTO mode now applies slight random imperfection (1-10 units) - skilled manual tuning can outperform AUTO!
- NEW: Same loss math for AUTO and MANUAL modes - no more zero-loss bypass in AUTO.
- FIXED: Combine settings now correctly saved and loaded from savegame (vehicles.xml).
- FIXED: profileCount cache correctly restored after loading savegame.
- FIXED: Auto crop detection now server-side only - prevents random value desync in multiplayer.
- IMPROVED: All mod settings (server + client) now stored in modSettings/ folder.
- IMPROVED: Dedicated server fully supported - each vehicle retains its own calibration profile.

Changelog 1.3.2.0:
- NEW: Physical Crop Loss System! Losses now reduce actual grain collected in bunker.
- NEW: Crop losses start at 95% engine load (was 100%).
- NEW: Progressive loss formula - higher overload = exponentially more loss.
- IMPROVED: Loss penalties now directly affect harvest yield for realistic gameplay.

Changelog 1.3.1.0:
- NEW: Settings menu reorganized into "Simulation" and "HUD & Visuals" sections.
- NEW: Draggable HUD! Right-click to toggle cursor, then drag HUD to move it.
- NEW: Independent Header Control (optional setting).
- NEW: HUD metrics now reset instantly when cutter is lifted/stopped.
- IMPROVED: Customizable HUD content (toggle individual elements).

Changelog 1.3.0.0:
- NEW: Yield Monitor! See real-time yield in t/ha or bu/ac (toggleable in settings) (#10)
- NEW: Completely rewritten load calculation logic based on Mass Throughput (t/h) instead of area.
- NEW: Added experimental support for NEXAT system (HUD & Physics).
- IMPROVED: HUD text is now bold for better visibility.
- IMPROVED: Fixed issue where HUD would disappear when switching vehicle components.

Changelog 1.2.1.0:
- Fixed productivity calculation displaying incorrect values (was 1000x too low)
- Improved accuracy of mass-to-volume conversion using actual crop density

Changelog 1.2.0.0:
- Added support for Cotton Harvesters
- Added partial support for Forage Harvesters
- Fixed Multiplayer Synchronization issues
- Fixed settings menu conflict with other mods
- Improved Unit System display (Imperial/Metric)

Changelog 1.1.0.0:
- New Feature: Added "Reset Settings" button to settings menu footer (key: X)
- UI Improvements: Added side descriptions for all settings in menu (tooltips)
- Localization: Full translation support for 10 languages (EN, DE, FR, PL, ES, IT, CZ, PT-BR, UK, RU)
- Bug Fixes: Improved settings menu stability
