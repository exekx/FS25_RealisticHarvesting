# 🗺️ Realistic Harvesting — Development Roadmap

[![Latest Stable](https://img.shields.io/badge/latest_stable_(main)-v1.6.6.1-green?style=for-the-badge&logo=github)](https://github.com/exekx/FS25_RealisticHarvesting)
[![Platform](https://img.shields.io/badge/Platform-FS25_%2F_GIANTS_Engine_10-blue?style=for-the-badge&logo=farming-simulator)](https://www.farming-simulator.com/)

> **Help shape the future of Realistic Harvesting!**
> Submit your ideas, feedback, and feature requests on [GitHub Issues](https://github.com/exekx/FS25_RealisticHarvesting/issues).

---

## 🌟 Vision & Goal

Realistic Harvesting transforms combine harvesters, forage harvesters, root harvesters, and specialty harvesters in Farming Simulator 25 into authentic agricultural machines. Through two-component biomass engine load modeling, three-layer moisture & microclimate physics, feederhouse clogging mechanics, mechanical wear integration, crop-specific calibration, and comprehensive farm analytics, our goal is to deliver the most complete and true-to-life harvesting simulation in FS25.

---

## 📊 Project Status Overview

| Stage | Scope / Version | Focus | Status |
| :--- | :--- | :--- | :--- |
| **Released (`main`)** | `v1.0.0.0` → `v1.6.6.1` (`2026-01-19` – `2026-12-31`) | Core load physics, coupled 2-stage calibration, 4-tab OEM Terminal, Crop Quality & Elevator Grading (`Class 1–4`), clogging & reverse visuals, 3-layer moisture, hold-to-measure 3D probes, GPU LUT `RH Map`, Field Dossier, 3D gyroscope, pure `RH_*` architecture, wear-provider display API, DS isolation & 27 languages | ✅ Released |
| **Planned — Short-Term** | `v1.6.6+` (Moisture Phase 2 — Remaining) | Tree-line / forest-belt shade microclimate scanner & extended moisture analytics in `Shift+J` | 📋 Planned |
| **Planned — Mid-Term** | `v1.6.6+ / v1.7.0` (Visual Harvest Audit) | Spatial pass recording (`.grle`) & `Shift+J` gradient audit maps for loss, overload, speed drops & incident pins | 📋 Planned |
| **Planned — Major** | `v1.7.0+` (Profiles & Sieve Leveling) | Internal 3D/4D self-leveling shoe detection for rigid combines & brand/model flow curves | 🔮 Planned |

---

## 📋 Planned Milestones (Future Roadmap)

| Priority | Milestone | Core Additions |
| :---: | :--- | :--- |
| **1** | **Moisture Engine Phase 2 (Remaining)** | Tree/forest-belt shade scanner & extended moisture analytics in `Shift+J` |
| **2** | **Visual Harvest Audit Maps (`Shift+J`)** | Recorded pass heatmaps for grain loss, engine overload, working speed drops & clogging incident pins |
| **3** | **Model-Specific Profiles & 3D/4D Slope Leveling (`v1.7.0+`)** | Internal 3D/4D hillside self-leveling shoe detection for rigid combines, brand/model flow curves & drum inertia |

### Milestone 1: Moisture Engine Phase 2 — Remaining Microclimate & Analytics
*Over-dry shatter loss and frozen topsoil physics shipped in `v1.6.6.0`; the remaining items expand field-edge shading and historical reporting.*
- [ ] **Tree-Line & Forest-Belt Shade Scanner:** Raycast/spatial canopy shade detection near tree lines and shelterbelts so shaded crop edges retain morning dew longer and dry more slowly than open sunlight.
- [ ] **Moisture Analytics & Cost Breakdown:** Extended moisture history, wet-harvest loss tracking, and crop drying-window insights integrated into the `Shift+J` Harvest Records terminal.

### Milestone 2: Visual Harvest Audit & Field Telemetry Maps
*Extending the `Shift+J` GPU LUT map engine from the 3-layer RH Map (moisture & real field boundaries) into real spatial post-harvest and live telemetry auditing.*
- [ ] **Live & Post-Harvest Pass Recording (`BitVectorMap` / `.grle`):** Compact per-savegame spatial bit-layer recording real cutter-width passes during active harvesting (`>= 2–3 m` step, zero hot-loop allocations, automatic overwrite on subsequent harvest or manual field/season clear).
- [ ] **Multi-Layer Audit Overlays in `Shift+J`:** Switchable smooth-gradient heatmap layers on top of the interactive field map:
  1. *Grain Loss Map (%):* Highlights clean zones vs. excessive loss bands caused by moisture, slope, or miscalibration.
  2. *Engine Load & Overload Map (%):* Visualizes sustained high-load corridors (`>= 95%`), slip-clutch zones, and power bottlenecks.
  3. *Effective Working Speed Map:* Reveals where the governor throttled speed down due to weeds, wet biomass, slopes, or surges.
- [ ] **Incident Pins & Cursor Diagnostics Inspector:** Interactive map markers at clogging/blockage and peak-loss coordinates, paired with hover readouts identifying the dominant cause at each point (moisture, slope, weeds, calibration, or overload).
- [ ] **Multiplayer Delta Sync:** Lightweight active-pass synchronization so clients see live harvest audit overlays without full-map network transfers.

### Milestone 3: Model-Specific Profiles & Dynamic 3D/4D Slope Sieve Leveling (`v1.7.0+`)
*Differentiating combine chassis capabilities and brand flow characteristics across vanilla and modded harvesters.*
- [ ] **Internal 3D / 4D Sieve Leveling Detection:** Automatically detect rigid-chassis combines equipped with internal self-leveling cleaning shoes (beyond full-body/axle leveling already covered in `v1.6.5.4`) to mitigate internal sieve cascade up to each machine's physical inclination limit.
- [ ] **Brand & Model Flow Curves:** Tailored moisture tolerance, drum inertia, and crop ingestion profiles mapped to individual combine architectures and modded machinery specs.

---

## ✅ Complete Released Version History (`v1.0.0.0` → `v1.6.6.1`)

### Development Eras Summary

| Era | Version Span | Timeframe | Headline Transformation |
| :---: | :--- | :--- | :--- |
| **Era 1** | `v1.0.0.0` – `v1.3.2.0` | Jan – Feb 2026 | Core motor load physics, MP settings sync, Yield Monitor, mass-flow model & physical crop loss |
| **Era 2** | `v1.4.0.0` – `v1.5.4.1` | Mar – Sep 2026 | `Shift+K` Calibration Terminal, 4 electronics tiers, ASABE power-balance model, NEXAT & 27-language handbook |
| **Era 3** | `v1.6.0.0` – `v1.6.4.3` | Sep – Oct 2026 | `Shift+J` Harvest Records, fleet/field ledger, diurnal moisture, native `rhm_Cutter` spec & root/specialty crops |
| **Era 4** | `v1.6.5.0` – `v1.6.5.5` | Nov – Dec 2026 | Wear provider API, tablet redesign, biomass physics, clogging, 3-layer moisture, 3D probes, `RH Map`, Field Dossier, 3D gyroscope & DS weather/HUD hotfix |
| **Era 5** | `v1.6.6.0` – `v1.6.6.1` | Dec 2026 | Coupled 2-stage calibration, 4-tab OEM Terminal, Crop Quality & Elevator Grading (`Class 1–4`), External Moisture API, GPU LUT `RH Map`, reverse animations/visuals, pure `RH_*` architecture, DS `allocReg` hotfix & `getWearAmount` API |

---

### Era 1 — Foundation & Core Physics (Jan – Feb 2026)

#### `v1.0.0.0` *(2026-01-19)*
- [x] Initial release of `FS25_RealisticHarvesting` with crop mass-quantity engine load factors, basic settings framework, and icon-based on-screen telemetry HUD.

#### `v1.1.0.0` *(2026-01-21)*
- [x] Added color-coded visual load feedback, side setting descriptions (tooltips), Reset Settings footer shortcut (`X`), and localization across 10 languages.

#### `v1.2.0.0` *(2026-01-30)*
- [x] Full client/server settings persistence and multiplayer synchronization.
- [x] Support for cotton harvesters, initial forage harvester support, and Metric/Imperial (`km/h` / `mph`, `t/h` / `bu/h`) unit switching.
- [x] Fixed compatibility issues with external currency mods and HUD/settings conflicts.

#### `v1.2.1.0` *(2026-01-31)*
- [x] Fixed `1000x` productivity scaling bug and added mass-to-volume conversion using real crop densities + Hungarian translation.

#### `v1.3.0.0` *(2026-02-08)*
- [x] Rewrote engine load around real mass throughput (`t/h`) via `LoadCalculator` and `fruitTypes.xml` crop calibration.
- [x] Added live **Yield Monitor** (`t/ha` / `bu/ac`), bold HUD typography, initial **NEXAT** modular harvester support, and component-switch HUD fixes.

#### `v1.3.1.0` *(Feb 2026)*
- [x] Added **Draggable HUD** with cursor toggle, reorganized settings into *Simulation* and *HUD & Visuals*, added `Independent Header Control` option, customizable HUD metrics, and instant idle reset when lifting headers.

#### `v1.3.2.0` *(2026-02-12)*
- [x] Introduced **Physical Crop Loss System** deducting real grain from bunker yield via an exponential overload curve starting at `95%` engine load.

---

### Era 2 — Calibration Terminal, Electronics Tiers & Power-Balance Engine (Mar – Sep 2026)

#### `v1.4.0.0` *(2026-03-03)*
- [x] Introduced interactive **Combine Calibration Terminal (`Right Shift + K`)** with manual sliders (`Rotor`, `Concave`, `Fan`, `Upper Sieve`, `Lower Sieve`, `Feeder`), neutral `50%` uncalibrated defaults, per-crop profiles, and +/- loss readout.
- [x] Migrated server/client settings to `modSettings/` and enabled dedicated-server per-vehicle profile persistence, camera lock protection, and HUD-visibility mod compatibility.

#### `v1.4.1.0` *(2026-03-03)*
- [x] Hardened DLC harvester compatibility, multi-combine helper speed limits, NEXAT `Shift+K` menu stability, and dedicated-server deferred `AUTO` crop calibration.

#### `v1.4.2.0` *(2026-03-12)*
- [x] Split combine tuning physics into **Processing Efficiency** and **Crop Loss** plus *Overload Shield* density-spike protection.
- [x] Refined forage (`0.051`), pickup (`0.35x`), root crop (potato, carrot, parsnip, onion), meadow/windrow (`_WINDROW`, `CUT_`), Precision Farming yield parity, vanilla working-speed caps, `RHM_Debug` (`-devWarnings`), and Spanish localization.

#### `v1.4.3.0` & `v1.4.3.1` *(2026-03-25 – 2026-03-29)*
- [x] Added **Shop Electronics Progression** packages, redesigned Calibration GUI, graphical HUD meters, and **7-page ESC In-Game Help Menu** with custom icons.
- [x] Refactored all scripts under global `RHM_` namespace, gated debug logging strictly behind `-devWarnings`, moved calibration losses down to `>=80%` load, and fixed DLC settings menu injection hooks.

#### `v1.5.0.0` *(2026-03-29)*
- [x] Added **External Moisture Integration** (moisture penalty toggle + HUD moisture `%` readout), `2%` Target Engine Load cruise deadzone, color-coded target load bar, corn grain vs. silage separation, and `rhm_inspect` diagnostic command.

#### `v1.5.1.0` *(2026-09-10)*
- [x] Replaced static crop lookup tables with the **Physical Power-Balance Equation** ($P_{total} = P_{base} + P_{header}(v) + P_{process}$) querying real PTO and ASABE specific crop energy dynamically.
- [x] Added **4-Tier Electronics Rebalance** (factory ±8% tolerance, strict manual Tiers 1–3, interactive Tier 4 one-click `AUTO` + continuous auto-trim) and dynamic fill-unit tank loss deduction.

#### `v1.5.2.0` *(2026-09-12)*
- [x] Added **Dynamic Map Crop Discovery** with localized `FruitType` names and runtime physical templates for custom/modded map crops.
- [x] Implemented **Multi-Tier AI Worker & Path Helper Calibration** (Tier 1: `±18%`, Tier 2: `±10%`, Tier 3: `±4%`, Tier 4: `0%` + live auto-trim) and contract leasing baseline spawn (`Tier 1`).

#### `v1.5.3.0` *(2026-09-17)*
- [x] Overhauled **In-Game Help** into a 9-page native handbook (`15` languages) and added **Interactive On-Screen Notification Banners**, **In-Cabin Overload Audio Alarm**, and `Right Shift + H` HUD toggle.
- [x] Added **Smooth Hydrostatic Cruise Control** (exponential $\tau$ smoothing, Hermite feeder entry ramp, per-crop speed memory) and `aiHelperTuning` player-setting protection.
- [x] Added compatibility mediation for in-cab interactive controls / head-tracking, `O(1)` ring buffers eliminating GC stutters, and full XML savegame schema registration.

#### `v1.5.4.0` & `v1.5.4.1` *(2026-09-17 – 2026-09-18)*
- [x] Resolved LMB camera/mouse freezes, automatic onboarding hint triggers, 9-slice notification optimization, encrypted DLC **NEXAT / NEXCO** `1100 HP` resolution, >32 specialization `bit32.bor` dirty-flag crash, and `RHM_Api.getEnginePowerHp()`.

---

### Era 3 — Harvest Analytics, Multi-Category Harvesters & Native Specializations (Sep – Oct 2026)

#### `v1.6.0.0` *(2026-09-20)*
- [x] Added **Viticulture (Grape & Olive)** harvester calibration, **Mechanical Cutterbar & Thresher Wear Losses**, official **`RHM_Api`** public integration API, smart 3-beep iMonitor-style alarm with test slider, free-floating HUD (`LMB` dock snap), and **Arcade Mode overhaul** (`0%` load/loss).

#### `v1.6.1.0` *(2026-09-23)*
- [x] Launched **Harvest Records & Field Job Counter (`Right Shift + J`)**: fullscreen 4-tab suite (Trip Odometer with `Right Shift + R`, Farm Fields ledger, Multi-Combine Fleet monitor, Multi-Season Analytics & Loss Root-Cause Scorecard).
- [x] Added **Native Diurnal Crop Moisture & Dew Simulation**, cockpit mini-badge, **Forage 3-Stage Power Split** (feed rolls / chopping drum / blower), straw chopper load penalty (`+15–20%`), swath pickup surge damping, defensive `pcall` purge, and **27-language localization parity** (`347` keys).

#### `v1.6.2.0` *(2026-10-06)*
- [x] Added **Middle Mouse Button (`MMB`)** in-cab HUD cursor & direct drag/cycle while `Shift+K` is open, **Unified 1024px `rhm_atlas` Texture Atlas**, **Live Weed Canopy Sensor** on HUD, **Smart Auto-Reset** with merged-field protection, rented/contract machine fleet tracking, and Slope/Weed simulation toggles.

#### `v1.6.3.0`, `v1.6.3.1` & `v1.6.3.2` *(2026-10-14)*
- [x] Added **Yield Monitor 8-Cell HUD Mode** (`kg/s`, `t/ha`, field progress `%`, net mass `t`), **OEM Modern vs. Precision Card** HUD typography layouts, **Harvester Diesel Fuel & Financial Margin Tracking** (`L`, `L/ha`, `L/t`, net revenue), **Smart Contiguous Merged-Field Clustering**, and **Pod Vegetable Harvester Support** (`peas`, `beans`, `spinach` with 3-slider calibration).
- [x] Added multi-tier crop filtering (`Shift+K` intersects bunker + cutter fruit types), fixed cotton harvester type preservation, MP player nicknames, strict non-combine exclusion, and headless dedicated-server `bit32.band` telemetry replication + AI headland/handover fixes.

#### `v1.6.4.0`, `v1.6.4.1`, `v1.6.4.2` & `v1.6.4.3` *(2026-10-16 – 2026-10-25)*
- [x] Introduced native **`rhm_Cutter` Specialization** and **Threshing Mechanism Classification Engine** (*Straw Walker*, *Axial Rotor*, *Hybrid APS*, *Forage*, *Root*, *Specialty*) with differentiated tare drag and nonlinear moisture/separation curves.
- [x] Added `3-way` Work Rate HUD cell (`AREA` ↔ `WORK RATE [LIVE]` ↔ `WORK RATE [AVG]`), modular carrier / crab-steering telemetry, intake-scaled grain tank loss deduction (clean `100%` tank fill), `1.8 km/h` vintage/low-HP governor support, foldable road-transit guards, and dynamic motor multiplier power resolution.

---

### Era 4 — Wear API, Tablet Redesign, Biomass Physics, Clogging & Governor Modes (Nov – Dec 2026)

#### `v1.6.5.0` *(2026-11-09)*
- [x] Added **Public Wear Provider Hook (`RHM_Api.registerWearProvider`)** allowing external mechanical wear systems to supply live engine power, worn-knife PTO drag, and thresher wear losses cleanly.
- [x] Unified pixel-accurate HUD column geometry, background transparency matching native FS25 HUDs, fixed Arcade breakdown freeze, and fixed `l10n_cs` Simplified Chinese localization.

#### `v1.6.5.1` *(2026-11-20)*
- [x] Delivered complete **Touchscreen Calibration Tablet Redesign (`Right Shift + K`)** with 1024px `tablet_frame.dds` chassis, radial telemetry gauges, rounded hover controls, smooth sub-pixel sliders, and **`PROFILES` Saved Crop Config Manager** (`profiles.xml`).
- [x] Added **13 Bindable Vehicle Hardware Actions** for external button boxes (`±5%` stepping & instant Tier 4 calibration), exported live load via `getMotorLoadPercentage`, removed legacy `AUTO/MANUAL` dichotomy in favor of explicit manual + `[AI AUTO-CALIB]` + 2.5s auto-trim, and eliminated AI worker calibration loss spikes across Tiers 1–4.

#### `v1.6.5.2` *(2026-12-01)*
- [x] Rewrote engine load physics into the **Two-Component Biomass Power-Balance Model** derived directly from live `FruitTypeDesc` & `FillTypeDesc` data (crop density, yield/m², straw MOG ratio, cut height, root-crop soil digging drag `7.0 HP/m`, forage stage split, weed drag, and clog drag).
- [x] Launched the **Feederhouse & Drum Clogging System (`RHM_CloggingSystem`)**: Warning (`35%`), Slip Clutch (`65%`), and Hard Blockage (`100%`) driven by overload (`>=95%`), moisture, weeds, surges, and poor settings — with hydraulic reverse (`Right Shift + B`), cutter reel reversal, 10s on-foot manual clearing (`Right Shift + C`) with 9-slice HUD progress bar, optional ground pile drop, AI `Auto-Recover`, 6 server settings, and custom 2D mechanical audio.
- [x] Added **3 Selectable Speed Governor Modes** (`Predictive PI` with 5.5m look-ahead & `dLoad/dt` lead damper, `Tier-Based`, `Classic`), **Custom `[SAVE PROFILE]` Modal** with quick tags + scrollable `PROFILES` list, live `SEP`/`CLN` diagnostic banners, wet-crop calibration relief (up to `+10%` excess moisture / `92%` loss suppression), **`rhm.*` 3D Cab Dashboard Bridge**, runtime integrity & conflict detection dialogs, and **`rhmDiag` Live Diagnostics Console Window** (`[REC]`/`[SNAP]` session export).

#### `v1.6.5.3` *(2026-12-07)*
- [x] Added **Weed Speed Relief & Early AI Slowdown (`enableWeedSlowdown`)**, external herbicide crop-protection scaling in `getLiveWeedRatio()`, and **Per-Cell HUD Display Mode Persistence** in `client.xml`.
- [x] Upgraded runtime conflict dialogs to automatically identify overriding external mod names/titles across 27 languages (`617` keys), raised default `targetEngineLoad` to `90%`, rebalanced wide forage harvesters & `getPowerDemandFactor` wear sync, refined `RShift+B`/`RShift+C` clearing, and re-exported `icon_FS25_RealisticHarvesting.dds` (`512x512 DXT1`).

#### `v1.6.5.4` *(2026-12-19)*
- [x] **Native 3-Layer Moisture & Microclimate Engine (`Grain`, `Straw/Dew`, `Soil`):** Unified `+4.0%` 3-zone Yellow -> Red balance, hopper & trailer tracking (`RHM_ContainerMoistureEvent`), `Built-in (RHM)` / `External Sync` toggle with integer `settings.xml` persistence, complete `OFF` enforcement, and active-intake-only combine moisture sensor.
- [x] **Two Custom 3D Handheld Probes:** `Grain Moisture Meter` (grain/standing crop, ignores stubble) & `Soil Moisture Probe` (soil, windrows & bales, filters non-crop heaps) with 1024px PBR textures, external binary `.i3d.shapes`, backlit 3D LCD readouts, custom 2D audio, and centered result popups.
- [x] **Fullscreen 3-Layer `RH Map` & `RHM_FieldScanner` (`Shift+J`):** `Surface Moisture`, `Soil Moisture`, and `My Fields` (merged clusters, custom plowed plots, active contracts) with smoothed native contours, event-driven updates, time-sliced baking, and two-phase load-screen prewarming.
- [x] **Redesigned `Farm Fields` & In-Place `Field Dossier`:** Deduplicated cards, lifecycle statuses, `[Active Contract]` / `[Past Contract]` ownership separation, nested straw tracking, and synced MP field duration.
- [x] **Universal 3D Body Gyroscope & Tramline Hysteresis:** Directional `Roll`/`Pitch` slope losses with hillside leveling detection (`AL`), `RHM_Api.getSlopeTelemetry`, and `9.0 m` look-ahead tramline hysteresis in `Adaptive (Look-Ahead)`.
- [x] **Equilibrium Clogging, Multi-Crop Physics & UX Polish:** Equilibrium clogging curve, removed ground pile drop on reverse and made AI workers immune to clogging, reorganized ESC settings into thematic sections, delayed bunker accounting fix, sorghum/sunflower chopper scaling, `Independent Header Start`, consistent `Esc`/keybind closing (`#92`), post-AI stop telemetry reset fix (`#90`), isolated 2D text render state across all overlays, hardened MP streams & single-bit `dirtyFlag`, **13-page ESC Help Guide**, and **27-language terminology overhaul (`827` keys)**, plus GIANTS TestRunner compliance.

#### `v1.6.5.5` *(2026-12-20)*
- [x] Fixed missing Mini-HUD on Dedicated Servers and remote multiplayer clients (`isNativeWeatherReady()` forecast sync guard), removed sticky update/draw re-entry latches, and replaced the static `controlledHudHooked` fallback with per-frame `_hudLayerDrawn` checks.

---

### Era 5 — Coupled Physics, Grain Quality, OEM Terminal & Pure RH Architecture (Dec 2026)

#### `v1.6.6.1` *(2026-12-31)*
- [x] **Dedicated Server & High-Res Map `allocReg` Hotfix (`#95`):** Enforced strict `g_dedicatedServer == nil` isolation across all client-only UI/HUD/map paths and added `getDensityMapSize()` `<= 4x` ratio guarding for `RH_MoistureMap` `groundTypeFilter` (eliminating `Error in allocReg` / `TiledBitmapOperationCompiler failed` on `16384x16384` maps & Low graphics).
- [x] **Wear Provider Display API (PR `#96`):** Added optional `getWearAmount(vehicle)` (`0..1`) callback in `RH_Api.registerWearProvider` and `RH_Api.getProviderWearAmount(vehicle)` (with `number`/`NaN` validation) wired into OEM Terminal, `Shift+J` Fleet/Trip pages, and `RH_Diagnostics`.

#### `v1.6.6.0` *(2026-12-30)*
- [x] **Coupled 2-Stage Asymmetric Threshing & Tailings Return (`0–100%`):** Directional separation/cleaning/tailings trade-offs, subtle factory `Base` ticks (static green slider boxes removed), read-only `[FACTORY]` presets, `Factory` reset, and unified 4-tab OEM Terminal (`Harvest` / `Settings` / `Systems` / `Profiles`) with Tier 3+ live `+/-` Advisor (legacy Classic Tablet renderer & `terminalStyle` removed).
- [x] **End-to-End Crop Quality & Elevator Grading (`Class 1–4`):** Volume-weighted tracking of Impurity, Damage, and Moisture across hoppers, trailers, silos, and trains (`+5% / 0% / -8% / -16%` tariffs in `Full (Pricing)` mode, 3-layer contract shielding, zero double-penalization with external moisture providers).
- [x] **Tier 4 Automation Strategies, `Auto-Trim` & `Anti-Slug`:** `Balanced` / `Quality` / `Max Output` strategies, optional `Auto-Trim` (`±2%` deadband), and optional `Anti-Slug` throttling from `20%` clog (both OFF by default).
- [x] **Over-Dry Shatter, Frozen Topsoil & Unloading Auger Load:** Brittle grain shatter/cracking below `minDry`, dry hardpan clod drag (`+0–28%`), frozen ground digging drag (`+0–50%` on root-crop `26.0 HP/m` share resistance), and unloading auger PTO load (`~7–10%`).
- [x] **Official External Moisture Provider API (`RH_Api.registerMoistureProvider`):** Priority-sorted registry (`api > global > grain`), `ctx.moistureMode` filtering, channel protection for `soil`/`forage`, fail-fast error handling, and full developer guide.
- [x] **8-Bit GPU LUT `RH Map` & Uniform Field Borders:** `255`-bin adaptive GPU LUT (`0` idle cost when closed, `500 ms` live updates when open), refreshed palettes, and uniform `2 m` (`4 m` on `4x+` maps) field borders.
- [x] **Reverse Header/Feeder Animations, Visuals & Free Driving After Jam:** Reversed reels, augers, intake drums, and feeder chains with live-table full-width crop flow vs empty-table dust particles (`RH_CutterReverseEffect`), free wheel movement after the one-shot `100%` blockage stop (thresher & header stay locked until cleared), and hydraulic feeder reversal (`RShift+B` / OEM button) allowed while backing up at any reverse speed.
- [x] **Realistic Clogging Rebalance, Pure `RH_*` Architecture & Polish:** Pure overload deadband raised to `>=103%`, `Sensor Progression`, `2`-mode Speed Governor (`Classic` removed), dynamic price-scaled electronics tiers (`±10/6/2/0%` AI variance), hold-to-measure 3D probes (**Grain Moisture Meter** & **Soil Moisture Probe**) + persistent multi-crop `< N / M >` silo scanner, single-source `modDesc.xml` version resolution, non-standard display-scaling HUD fixes, hardened MP/DS sync & spectator isolation, **14-page ESC Help Guide**, and **27 languages (`832` keys)**.

---

*Note: This roadmap is updated as releases ship and planned milestones move into development.*
