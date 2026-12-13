# 🗺️ Realistic Harvesting — Development Roadmap

[![Latest Stable](https://img.shields.io/badge/latest_stable_(main)-v1.6.5.3-green?style=for-the-badge&logo=github)](https://github.com/exekx/FS25_RealisticHarvesting)
[![In Development](https://img.shields.io/badge/in_development-v1.6.5.4--beta--5-orange?style=for-the-badge&logo=github)](https://github.com/exekx/FS25_RealisticHarvesting)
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
| **Released (`main`)** | `v1.0.0.0` → `v1.6.5.3` (`2026-01-19` – `2026-12-07`) | Core load physics, calibration tablet, harvest analytics, clogging system, 3 governor modes, wear API & 27 languages | ✅ Released |
| **Active Development** | `v1.6.5.4-beta-5` (`dev-moisture-system`) | Native 3-layer moisture engine, terrain microclimate, 3D handheld probes, hopper/trailer tracking & 3D body gyroscope hillside leveling | 🚧 In Beta |
| **Planned — Short-Term** | `v1.6.5.x` (Moisture Phase 2) | Tree-line shade microclimate, over-dry shatter loss, extended moisture analytics in Harvest Records | 📋 Planned |
| **Planned — Mid-Term** | `v1.6.6+` (Visual Harvest Audit) | Spatial pass recording (`.grle`) & `Shift+J` gradient audit maps for loss, overload, speed drops & incident pins | 📋 Planned |
| **Planned — Major** | `v1.7.0+` (Next-Gen Threshing & Terrain) | Asymmetric sieve/tailings trade-offs, Tier 4 automation strategies, 3D/4D slope leveling & brand curves | 🔮 Planned |

---

## 🚧 Currently in Active Development (`v1.6.5.4` — Beta Cycle)

### Implemented in Beta (`beta-1` – `beta-5`)
- [x] **Universal 3D Body Gyroscope & Hillside Leveling Support:** World-space threshing-body `Roll`/`Pitch` sensor decoupled from wheels and specific specs — natively supporting auto-leveling, `movingPart` reference-frame leveling, axle-lifting leveling, manual leveling, and rigid combines, plus directional Roll/Pitch loss curves, `getTerrainHeightAtWorldPos` terrain slope comparison, `RHM_Api.getSlopeTelemetry`, and live `rhmDiag` `AL` readouts.
- [x] **Native 3-Layer Moisture Engine (`Grain`, `Straw/Dew`, `Soil`):** Standalone diurnal and weather moisture physics with terrain microclimate adjustments (elevation, slope aspect, field edges, and 2D spatial noise), harvest window forecasts, and midnight rollover fix.
- [x] **Two Custom 3D Handheld Field Probes:**
  - `RHM ProGrain M1` grain/swath analyzer with 1024px PBR textures, animated screw-down grinder lid, backlit zero-lag 3D LCD display, custom 2D scan/completion audio, and centered measurement popup.
  - `RHM TerraProbe S1` contoured soil probe with 1024px PBR textures, backlit 3D LCD readout, custom 2D probe audio, and root-crop soil feedback.
- [x] **Crop-Category Moisture Isolation & Auto-Classification:** Dedicated `SOIL` mode for subterranean root crops (driving digging drag, wet soil adhesion, clogging, and turbine Green Zone shifts without false grain rain penalties), strict blocking of root crops on the grain meter, and automatic moisture classification for custom modded crops.
- [x] **Hopper & Trailer Moisture Tracking (`RHM_ContainerMoistureEvent`):** Grain moisture transfers from combine hoppers into trailers, persists per container across savegame reloads (`realisticHarvestingData.xml`), and syncs in multiplayer (excluding `SOIL` mode from grain tank accumulation).
- [x] **Configurable Moisture Source & `OFF` Enforcement:** Selectable `Native` vs. `External Sync` source with protected `SOIL`/`FORAGE` crop limits, integer `settings.xml` persistence, multiplayer client weather/trend parity, and complete lockout across probes (`---` LCD & popup), `Shift+K` (`OFF`), HUD, Green Zones, and `RHM_Api` when moisture physics are disabled.
- [x] **Control, Physics & Text Polish:** Added `Independent Header Start` ESC setting toggle with MP sync, moisture-aware predictive look-ahead speed entry, `1.35x` `Realistic` difficulty scaling on moisture/slope/calibration losses, isolated 2D text render states across all overlays, and full 27-language localization (`715` keys per file).

### Remaining for `v1.6.5.4` Stable Release
- [ ] **Closed Beta Balance Tuning:** Final refinements to moisture drying curves, wet-soil drag, and probe UX based on tester feedback.
- [ ] **ESC In-Game Help Documentation:** Add a dedicated help chapter covering the 3-layer moisture model and handheld field probes.
- [ ] **Pre-Release Verification & Sync:** Synchronize `README.md`, `modDesc.xml` descriptions (`<en>/<de>/<fr>`), `Changelog.md`, and pass full GIANTS TestRunner validation before merging to `main`.

---

## 📋 Planned Milestones (Future Roadmap)

| Priority | Milestone | Core Additions |
| :---: | :--- | :--- |
| **1** | **Moisture Engine Phase 2** | Tree/forest-belt shade scanner, over-dry brittle shatter loss, moisture analytics in `Shift+J` |
| **2** | **Visual Harvest Audit Maps (`Shift+J`)** | Recorded pass heatmaps for grain loss, engine overload, working speed drops & clogging incident pins |
| **3** | **Asymmetric Threshing & Tier 4 AI (`v1.7.0`)** | Directional sieve/tailings recirculation trade-offs, rotor vs. straw/grain damage, 3 Tier 4 automation strategies |
| **4** | **Model-Specific Profiles & Slope Leveling** | 3D/4D hillside self-leveling shoe detection, brand/model flow curves & drum inertia |

### Milestone 1: Moisture Engine Phase 2 (Microclimate & Over-Dry Physics)
*Expanding the native moisture foundation into full field-edge microclimate shading, heat-shatter penalties, and historical moisture analytics.*
- [ ] **Tree-Line & Forest-Belt Shade Scanner:** Raycast/spatial canopy shade detection near tree lines and shelterbelts so shaded crop edges retain morning dew longer and dry more slowly than open sunlight.
- [ ] **Over-Dry Shatter Loss:** When fragile crops (such as canola and cereals) drop well below equilibrium moisture (`< limit - 3%`) in afternoon heat, high rotor/reel speed triggers brittle header & threshing shatter losses.
- [ ] **Moisture Analytics & Cost Breakdown:** Extended moisture history, wet-harvest loss tracking, and crop drying-window insights integrated into the `Shift+J` Harvest Records terminal.

### Milestone 2: Visual Harvest Audit & Field Telemetry Maps
*Extending the `Shift+J` RLE gradient map engine from estimated landscape moisture into real spatial post-harvest and live telemetry auditing.*
- [ ] **Live & Post-Harvest Pass Recording (`BitVectorMap` / `.grle`):** Compact per-savegame spatial bit-layer recording real cutter-width passes during active harvesting (`>= 2–3 m` step, zero hot-loop allocations, automatic overwrite on subsequent harvest or manual field/season clear).
- [ ] **Multi-Layer Audit Overlays in `Shift+J`:** Switchable smooth-gradient heatmap layers on top of the interactive field map:
  1. *Grain Loss Map (%):* Highlights clean zones vs. excessive loss bands caused by moisture, slope, or miscalibration.
  2. *Engine Load & Overload Map (%):* Visualizes sustained high-load corridors (`>= 95%`), slip-clutch zones, and power bottlenecks.
  3. *Effective Working Speed Map:* Reveals where the governor throttled speed down due to weeds, wet biomass, slopes, or surges.
- [ ] **Incident Pins & Cursor Diagnostics Inspector:** Interactive map markers at clogging/blockage and peak-loss coordinates, paired with hover readouts identifying the dominant cause at each point (moisture, slope, weeds, calibration, or overload).
- [ ] **Multiplayer Delta Sync:** Lightweight active-pass synchronization so clients see live harvest audit overlays without full-map network transfers.

### Milestone 3: Asymmetric Threshing Physics & Tier 4 Automation Strategies (`v1.7.0`)
*Moving from symmetric deviation bands to realistic directional agricultural trade-offs: balancing grain loss against cleaning shoe load, sample cleanliness, and horsepower.*
- [ ] **Directional Asymmetric Sieve & Cleaning Physics:**
  - *Over-Opening Upper Chaffer / Sieves:* Keeps rear sieve grain loss near `0%`, but pushes excess MOG, chaff, and unthreshed ears into the **tailings / returns elevator** (`0–100%`), increasing processing power ($P_{process}$) and risking cleaning shoe choke in dense crops.
  - *Under-Opening Sieves:* Produces a clean tank sample at the cost of steep exponential grain loss over the rear of the shoe.
- [ ] **Rotor Speed & Aerodynamic Fan Trade-Offs:** Over-spinning guarantees kernel detachment while crushing straw and risking grain damage; under-spinning saves power and preserves straw swath quality at higher unthreshed-head risk. Excessive fan airflow blows light seeds (canola, oats, grass), while insufficient airflow compacts the chaff mat.
- [ ] **Tier 4 (`Opti-Harvest AI`) Automation Strategies:** Selectable strategy presets directly inside the `Shift+K` Calibration Terminal:
  1. **Minimum Loss / Throughput:** Biases chaffer and rotor toward maximum capacity and minimal rear losses, accepting heavier tailings recirculation.
  2. **Maximum Grain Cleanliness:** Tightens sieves and optimizes fan airflow for peak tank sample purity.
  3. **Balanced / Fuel Economy:** Targets the efficiency center of the physical crop band for steady throughput and fuel economy.

### Milestone 4: Model-Specific Profiles & Dynamic 3D/4D Slope Sieve Leveling
*Differentiating combine chassis capabilities and brand flow characteristics across vanilla and modded harvesters.*
- [ ] **Internal 3D / 4D Sieve Leveling Detection:** Automatically detect rigid-chassis combines equipped with internal self-leveling cleaning shoes (beyond full-body/axle leveling already covered in `v1.6.5.4-beta-4`) to mitigate internal sieve cascade up to each machine's physical inclination limit.
- [ ] **Brand & Model Flow Curves:** Tailored moisture tolerance, drum inertia, and crop ingestion profiles mapped to individual combine architectures and modded machinery specs.

---

## ✅ Complete Released Version History (`main` Branch: `v1.0.0.0` → `v1.6.5.3`)

### Development Eras Summary

| Era | Version Span | Timeframe | Headline Transformation |
| :---: | :--- | :--- | :--- |
| **Era 1** | `v1.0.0.0` – `v1.3.2.0` | Jan – Feb 2026 | Core motor load physics, MP settings sync, Yield Monitor, mass-flow model & physical crop loss |
| **Era 2** | `v1.4.0.0` – `v1.5.4.1` | Mar – Sep 2026 | `Shift+K` Calibration Terminal, 4 electronics tiers, ASABE power-balance model, NEXAT & 27-language handbook |
| **Era 3** | `v1.6.0.0` – `v1.6.4.3` | Sep – Oct 2026 | `Shift+J` Harvest Records, fleet/field ledger, diurnal moisture, native `rhm_Cutter` spec & root/specialty crops |
| **Era 4** | `v1.6.5.0` – `v1.6.5.3` | Nov – Dec 2026 | Wear provider API, tablet redesign, biomass power physics, clogging system, 3 governor modes & `rhmDiag` |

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

---

*Note: This roadmap is updated continuously as beta milestones ship and planned features move into active development.*
