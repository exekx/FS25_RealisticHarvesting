# 🗺️ Realistic Harvesting — Development Roadmap

> **Help shape the future of Realistic Harvesting!**
> Submit your ideas, feedback, and feature requests on [GitHub Issues](https://github.com/exekx/FS25_RealisticHarvesting/issues).

---

## 🌟 Vision & Goal
Realistic Harvesting transforms combine harvesters, forage harvesters, root harvesters, and specialty harvesters in Farming Simulator 25 into authentic agricultural machines. Through two-component biomass engine load modeling, feederhouse clogging mechanics, equipment degradation, crop-specific calibration, and detailed farm analytics, our goal is to deliver the most comprehensive harvester simulation in FS25.

---

## ✅ Completed Milestones

The following systems are implemented and active in **v1.6.5.2**:

*   [x] **Two-Component Biomass Engine Load Model (`v1.6.5.2`):** Real-time power balance ($P_{total} = P_{base} + P_{header}(v) + P_{process} + P_{soil}$) derived from live FS25 `FruitTypeDesc` & `FillTypeDesc` data (crop density, yield per m², straw/stem MOG ratio, and cut height), including forage stage decomposition (feed rolls / chopping drum / blower) and root-crop soil adhesion drag.
*   [x] **3-Mode Speed Governor (`v1.6.5.2`):** Selectable between **Predictive PI** (crop Look-Ahead scanning incl. pre-topped root crops + `dLoad/dt` Lead Damper & raw-flow feedforward for zero-overshoot entry at any target load `70–100%`), **Tier-Based** (physical engine bogging >= 94% on player Tier 1–2, Predictive PI on Tier 3–4 & AI), and **Classic**.
*   [x] **Feederhouse & Drum Clogging System (`v1.6.5.2`):** Progressive Warning (`35%`), Slip Clutch (`65%`), and Hard Blockage (`100%`) states driven by sustained overload, moisture excess, weed density, mass surges, and calibration risk. Includes hydraulic feeder/cutterbar reverse (`Right Shift + B`), on-foot manual clearing (`Right Shift + C`), optional ground pile drop, optional auto-slowdown (`>65%`), AI Auto-Recover, and dedicated 2D audio.
*   [x] **Physical & Visual Crop Loss System:** Progressive and exponential grain loss penalties scaled directly at the grain tank intake across speed overload, calibration deviation, moisture, mechanical wear, slope cascade, and clogging drag.
*   [x] **Redesigned Calibration Tablet (`Right Shift + K`, `v1.6.5.1–1.6.5.2`):** High-resolution touchscreen terminal with radial gauges, live `SEP`/`CLN` diagnostic banners, `ALL` + `PROFILES` tabs, custom-named profile saving modal with quick tags, and 13 bindable external vehicle control actions for hardware button boxes.
*   [x] **Harvest Records & Fleet Analytics Terminal (`Right Shift + J`):** Fullscreen 4-tab management suite with resettable Trip Odometer (`Right Shift + R`), Farm Fields overview (`All` / `Owned` / `Contracts` filters, fuel & net margin, merged-field clustering), Active Fleet & Seasonal/Sold Archives, and Loss Root Cause Scorecard.
*   [x] **Dual-Mode & Dual-Layout Telemetry HUD (`v1.6.3.0–1.6.5.0`):** Compact (4-cell) and Yield Monitor (8-cell) modes with `OEM Modern` and `Precision Card` layouts, MMB in-cab cursor interaction, and automatic magnetic docking under F1 / Precision Farming.
*   [x] **4-Tier Shop Electronics & AI Auto-Tuning:** Configurable from Tier 1 (Manual Mechanical) through Tier 4 (Opti-Harvest AI with `AI AUTO-CALIB` and live moisture auto-trim), plus unified AI/Courseplay tuning (`Keep Player` / `Always Auto` / `Disabled`).
*   [x] **Full Harvester Category Coverage & Moisture System:** Dedicated calibration and load physics for Grain (Straw Walker, Axial Rotor, Hybrid APS), Forage, Root Crops, Pod Vegetables (beans/peas/spinach), Cotton, Sugarcane, Grapes, and Olives, plus diurnal moisture simulation and live Moisture System integration.
*   [x] **Mechanical Wear & Weed Canopy Drag:** Live weed sampling across the cutterbar (header & drum drag), cutterbar/thresher wear degradation, and external wear provider support (`RHM_Api.registerWearProvider`).
*   [x] **3D Cab Dashboard Telemetry Bridge (`rhm.*`) & Public API (`RHM_Api`):** Native dashboard channels (`RHM_DashboardBridge`) and read-only external mod integration API with runtime integrity guard.
*   [x] **In-Game Live Diagnostics (`rhmDiag`):** Floating real-time telemetry, power breakdown, gate check, and entry-trace logger (`REC` / `SNAP` focused capture) for troubleshooting and balancing.
*   [x] **Full Multiplayer & 27-Language Localization:** Server-authoritative simulation, high-frequency stream sync, and full localization across all 27 FS25 languages.

---

## 🚀 Upcoming Milestones

Based on community feedback and realism goals, the next planned milestones focus on deeper machine differentiation and threshing trade-offs:

```
┌─────────────────────────────────────────────────────────────────────────────┐
│                           UPCOMING MILESTONES                               │
├───────────────────────────────┬─────────────────────────────────────────────┤
│ 1. Asymmetric Threshing & AI  │ Sieve trade-offs, tailings load, strategies │
│ 2. Model-Specific & Terrain   │ 3D/4D sieve leveling, brand curves, profiles│
└───────────────────────────────┴─────────────────────────────────────────────┘
```

---

### Milestone 1: Asymmetric Threshing Physics & Multi-Strategy Automation (Trade-Off Dynamics)
*Realistic multi-criteria calibration physics: balancing grain loss vs. cleaning shoe load, grain cleanliness, and mechanical power.*

*   **Directional Asymmetric Sieve & Cleaning Physics:**
    *   **Over-Opening Upper Chaffer / Sieves:** Opening sieves beyond tolerance keeps sieve losses near zero, but pushes excess MOG (material other than grain), broken straw, and unthreshed ears into the **tailings/returns elevator** ($0\text{--}100\%$), adding extra engine load ($P_{process}$) and shoe overload risk in dense crops.
    *   **Under-Opening Sieves:** Ultra-clean grain sample in the tank, but steep exponential grain loss over the rear of the shoe.
    *   **Rotor Speed vs. Grain Integrity & Straw Quality:** Over-spinning eliminates unthreshed head losses at the cost of higher engine power, crushed straw volume, and grain crack/damage risk; under-spinning saves power and preserves straw length, but increases unthreshed losses.
    *   **Fan RPM Aerodynamics:** Excessive airflow ejects light seeds (canola, oats, grass); insufficient airflow compacts the chaff mat on the sieves.
*   **Operator Automation Strategies (Tier 4 / Opti-Harvest AI):**
    *   Selectable Tier 4 strategy profiles directly on the calibration terminal:
        1. **"Minimum Loss / Throughput":** Biases sieves toward higher capacity and elevates rotor speed to minimize rear losses, accepting heavier tailings recirculation.
        2. **"Maximum Grain Cleanliness":** Restricts sieves and tunes fan airflow for maximum sample purity.
        3. **"Balanced / Fuel Economy":** Targets the optimal center of the physical crop band for fuel efficiency and steady throughput.

---

### Milestone 2: Model-Specific Profiles & Dynamic Slope Sieve Leveling
*Expanding the existing threshing architecture engine (Straw Walker vs. Single Axial Rotor vs. Hybrid Twin-Rotor) with machine-level physical capabilities.*

*   **3D/4D Self-Leveling Sieve Detection:** Machines equipped with hillside/3D/4D cleaning leveling automatically mitigate slope cascade losses up to their physical inclination limit, while fixed-shoe combines suffer realistic hillside losses.
*   **Brand & Model Flow Curves:** Fine-tuned moisture tolerance, drum inertia, and crop flow characteristics tailored to individual combine specs and mod machines.

---

*Note: This roadmap reflects active development priorities and may be adjusted based on community feedback, technical feasibility, and GIANTS Engine updates.*
