# Realistic Harvesting — Farming Simulator 25

[![Version](https://img.shields.io/badge/version-1.6.5.4-green?style=for-the-badge&logo=github)](https://github.com/exekx/FS25_RealisticHarvesting)
[![FS25](https://img.shields.io/badge/FS25-Compatible-blue?style=for-the-badge&logo=farming-simulator)](https://www.farming-simulator.com/)
[![Multiplayer](https://img.shields.io/badge/Multiplayer-Supported-brightgreen?style=for-the-badge&logo=users)](https://github.com/exekx/FS25_RealisticHarvesting)
[![License](https://img.shields.io/badge/License-GPLv3-blue?style=for-the-badge&logo=gnu)](LICENSE)
[![Roadmap](https://img.shields.io/badge/Roadmap-blue?style=for-the-badge&logo=map)](ROADMAP.md)
[![Discord](https://img.shields.io/discord/1479017497209471036?color=7289da&label=Discord&logo=discord&style=for-the-badge)](https://discord.gg/Dc2CvZJqU4)

> **"Your combine now behaves like a real, heavy agricultural machine. Push it too hard — and you'll pay the price."**

---

## 📥 Official Download & Links

- 🌐 **Official Download:** **[kingmods.net by exekx](https://www.kingmods.net/en/fs25/mods/73932/realistic-harvesting)**
- 💬 **Community & Support:** [Discord Server](https://discord.gg/Dc2CvZJqU4)
- 🐛 **Bugs & Suggestions:** [GitHub Issues](https://github.com/exekx/FS25_RealisticHarvesting/issues)
- 🌾 **Recommended Integrations:** [Precision Farming](https://www.farming-simulator.com/mod.php?mod_id=318936) · [Moisture System](https://www.farming-simulator.com/mod.php?mod_id=354130&title=fs2025) · [Realistic Mechanical Systems](https://github.com/Squallqt/FS25_RealisticMechanicalSystems)

---

## 🌾 Part I: Mod Overview — What & Why?

### The Problem in Vanilla FS25
In base Farming Simulator 25, combines behave like arcade mowers. You can mount a 14-meter cutterbar onto an underpowered harvester, set cruise control to 10–12 km/h through fertilized dense wheat, and harvest with zero engine bog-down, zero calibration trade-offs, zero feeder plugging, and zero grain loss.

### The Realistic Harvesting Solution
**Realistic Harvesting** rebuilds combine harvesting physics from the ground up using a **two-component biomass power-balance engine** derived directly from live FS25 `FruitTypeDesc` & `FillTypeDesc` data and ASABE standards:

$$P_{total} = P_{base} + P_{header}(v) + P_{process} + P_{soil}$$

1. **$P_{base}$ — Parasitic Mechanical Friction (~8–10% HP):** Driveline drag, hydraulic pumps, and empty rotor/chopper inertia differentiated across straw walker, axial rotor, hybrid APS, forage, and root harvesters.
2. **$P_{header}(v)$ — Cutting & Ingestion Drag:** PTO demand pulled from cutter specs and working width, scaling with ground speed ($v$), mechanical knife wear, and live weed canopy resistance.
3. **$P_{process}$ — Two-Component Biomass Processing ($\dot{m} \times E_{spec}$):** Energy required to thresh grain, chop straw/MOG, lift and separate root biomass, or compress/chop/blow silage forage — scaling with real mass flow (t/h), moisture content, weed drum wrapping, clogging mat drag, and calibration efficiency.
4. **$P_{soil}$ — Root Digging & Wet Soil Adhesion:** Root harvesters lifting subterranean crops (potatoes, sugar beets, carrots, parsnips, onions) incur active digging drag ($7.0\text{ HP/m}$ + wet soil adhesion), while surface vegetables (beans, peas, spinach) bypass soil cutting resistance.

When engine demand climbs toward capacity, the speed governor smoothly regulates cruise speed to maintain your target engine load. Push too hard without the limiter, ignore severe moisture/weed conditions, or run poorly calibrated sieves — and you suffer **physical grain loss**, **in-cab acoustic warnings**, and **progressive feederhouse clogging**.

![Gameplay Action](docs/images/gameplay.png)
*Authentic field operation: the harvester dynamically regulates speed based on crop biomass, engine load, terrain, and machine calibration.*

---

### 🌟 Key Feature Highlights (v1.6.5.2)

- **3-Mode Speed Governor (`Predictive PI`, `Tier-Based`, `Classic`):** Choose between **Predictive PI** (scans standing crop ahead of the header including pre-topped root crops, learns real field yield, and uses a `dLoad/dt` Lead Damper + raw-flow feedforward for overshoot-free landing on any target load `70–100%`), **Tier-Based** (authentic physical bogging `>=94%` on player Tier 1–2 machines; Predictive PI on Tier 3–4 & AI), or **Classic**.
- **Feederhouse & Drum Clogging System (`Right Shift + B` / `Right Shift + C`):** Sustained overload (`>=95%`), damp crops, heavy weeds, mass surges, and tight calibration risk progressively jam the feederhouse through **Warning (`35%`)**, **Slip Clutch (`65%`)**, and **Hard Blockage (`100%`)**, complete with hydraulic reverse clearing, on-foot manual clearing, optional ground straw piles, and AI auto-recovery.
- **Redesigned Touchscreen Calibration Tablet (`Right Shift + K`):** High-res tablet frame with radial telemetry gauges, live `SEP` / `CLN` diagnostic banners (`TIGHT CONCAVE / HIGH DRAG`, `HIGH AIRFLOW / BLOWOUT LOSS`, etc.), custom-named saved profiles (`PROFILES` tab with quick tags), and **13 bindable vehicle inputs** for button boxes.
- **Dual-Mode & Dual-Layout Telemetry HUD (`Right Shift + H`):** Switch between **Compact (4-Cell)** and **Yield Monitor (8-Cell)** with **OEM Modern** or **Precision Card** styles, click-to-cycle metrics, MMB in-cab cursor dragging, and seamless magnetic docking under F1 / Precision Farming.
- **Harvest Records & Fleet Analytics (`Right Shift + J`):** Fullscreen 4-tab journal with resettable Trip Odometer (`Right Shift + R`), Farm Fields ledger (`All` / `Owned` / `Contracts` filters, fuel burn & net margin, merged-field clustering), Active Fleet & Seasonal/Sold Archives, and Loss Root Cause Scorecard.
- **4-Tier Shop Electronics Progression:** Progress from Tier 1 (Basic Mechanical) through Tier 4 (Opti-Harvest AI with one-click `AI AUTO-CALIB` and live moisture auto-trim).
- **3D Cab Dashboard Bridge (`rhm.*`) & Public Integration API (`RHM_Api`):** Native dashboard channels and read-only telemetry / wear provider hooks (`RHM_Api.registerWearProvider`) for seamless cross-mod integration.
- **Comprehensive 11-Chapter Handbook (`ESC → In-Game Help`) & 27 Languages:** Full in-game guide and UI localized across all 27 FS25 languages.

---

## 🎮 Part II: Player's Mini-Guide (How to Play)

### Step 1: Quick Start (Your First 5 Minutes)
1. **Purchase or lease a combine** in the shop and choose an **RHM Electronics** package (`Tier 1–4`).
2. Enter the cabin, turn on the combine, lower the header, and drive into the crop.
3. The **telemetry HUD** appears automatically in the top-left corner (docked beneath Precision Farming or the F1 help box).
4. **Watch the Engine Load indicator:**
   - 🟢 **Under 80% (Green):** Safe zone — **0.0% overload loss**.
   - 🟡 **80% – 95% (Yellow):** High throughput — minor operational losses (~0.5–2%).
   - 🔴 **Above 95% (Red Alert):** Critical overload! Speed slows down (if limiter is active), in-cabin terminal chimes sound, and feeder clogging begins to accumulate.
5. **Key Controls:**
   - **Middle Mouse Button (`MMB`):** Toggle in-cab mouse cursor to drag the HUD or click-cycle HUD cells.
   - **`Right Shift + K`:** Open the **Combine Calibration Terminal**.
   - **`Right Shift + J`:** Open **Harvest Records & Fleet Analytics**.
   - **`Right Shift + H`:** Show / hide the telemetry HUD.
   - **`Right Shift + R`:** Hold 1.5s in cab for quick Trip Counter reset.
   - **`Right Shift + B`:** Stop completely and hold in cab to reverse a slipped/clogged feederhouse.
   - **`Right Shift + C`:** Hold on foot near the cutterbar to manually clear a 100% hard blockage (Realistic clogging mode).

---

### Step 2: Reading & Customizing the Telemetry HUD

The HUD supports **Compact (4-Cell)** mode and an expanded **Yield Monitor (8-Cell)** mode (live mass flow `kg/s`, session average yield `t/ha`, field progress `%`, clean mass odometer `t`), switchable in `ESC → General Settings` together with **OEM Modern** or **Precision Card** layouts and magnetic docking directly beneath the FS25 Control Group.

| Yield Monitor (8-Cell Active Harvest) | Clog Warning & Slip-Clutch Telemetry | Magnetic Dock Under Control Group |
|:---:|:---:|:---:|
| <img src="docs/images/hud_yield_monitor.png" width="320" alt="8-Cell Yield Monitor HUD" /> | <img src="docs/images/hud_yield_monitor_clog.png" width="320" alt="8-Cell HUD Clogging Warning" /> | <img src="docs/images/hud_docked.png" width="240" alt="HUD Docked Under Control Group" /> |

- **Top Row:** Engine Load (`%`) with dynamic `SLUG` / `SLIP` clogging percentage badge, Grain Loss (`%`) with live operator grade (`[A]`–`[D]`) & target threshold, Crop Moisture (`%`), and Weed Density (`%`).
- **Bottom Row (Yield Monitor 8-Cell):** Real-time throughput (`kg/s`), running yield (`t/ha`), current field worked area & `%` complete, and net harvested crop mass (`t`).
- **Moveable:** Hold/click **Middle Mouse Button (`MMB`)** to drag the HUD anywhere on screen, or enable magnetic auto-docking in **HUD & Visuals** settings.

#### Core HUD Metrics:
| Metric | Behavior |
|:---|:---|
| **Engine Load %** | Mechanical engine demand (`0–100%+`) with adaptive stress bar (white → yellow → pulsing red). |
| **Crop Loss % / Speed** | **Loss View:** Live throughput/settings/moisture/wear/slope loss % alongside predicted calibration target (`0.0%` at idle).<br>**Speed View:** Current ground speed alongside active dynamic governor speed limit (`6.4 / 6.5 km/h`). *(Click cell to toggle)* |
| **Weed Density / Moisture** | **Weed View:** Live weed density across the cutterbar (`%`), adding header and drum resistance.<br>**Moisture View:** Crop moisture `%` with diurnal/weather impact. *(Click cell to toggle)* |
| **Yield / Work Rate / TPH** | Click-to-cycle between swath yield (`t/ha` or `bu/ac`), live/session average acreage rate (`ha/h` or `ac/h`), and mass throughput (`t/h`). |

> 💡 **Interactive HUD Controls:** Click **MMB** inside the cab (even while `Right Shift + K` is open!) to click-cycle cells or drag the HUD. Dragging near the top-left F1 / Precision Farming box magnetically snaps it cleanly back into place.

---

### Step 3: Speed Governor Modes & Crop Loss Physics

#### 3 Selectable Speed Governor Algorithms (`ESC → Game Settings`)
1. **Predictive PI *(Default)*:** Releases artificial empty-ground speed caps, scans 5.5m / 2.5m ahead of the header for standing crop (including un-topped sugarbeet/potatoes), predicts working speed using learned field yield, and uses an unlagged raw-flow feedforward + `dLoad/dt` Lead Damper so speed finishes settling smoothly right as load reaches your `Target Engine Load` setpoint (`70–100%`).
2. **Tier-Based:** Gives old/basic player combines (**Tier 1–2**) pure mechanical character — no automatic cruise cap below `94%` load, only physical engine bogging at `>=94%`; **Tier 3–4** and **AI workers** use **Predictive PI**.
3. **Classic:** Preserves the legacy `5.5 / 3.5 km/h` entry ramp and dual-loop smoothing.

#### Crop Loss & Alert Physics
1. **Overload Losses:** Safe under `80%` load (`0.0%`), progressive from `80–100%`, steep exponential spill above `100–110%+`.
2. **Calibration & Subsystem Losses:** Misaligned rotor, concave, fan speed, or sieves hurt efficiency (`EFFICIENCY -%`) and increase losses (`PREDICTED LOSS`). Optimal tuning grants up to a **+5.0% speed/efficiency bonus**.
3. **Environmental & Mechanical Drag:** Heavy weeds add up to **+15% header** and **+25% drum** resistance; damp crops add moisture drag & separation loss (with up to **92% moisture loss relief** when tuned into the moisture-adapted Green Zone); hillsides induce sieve cascade loss; knife & rotor wear degrade output and raise fuel draw.
4. **In-Cabin Warning Buzzer:** Terminal chimes trigger inside the cab when **Engine Load > 95%** or **Crop Loss > 4.0%** (`Smart 3 Beeps` with 18s grace or `Continuous`).

---

### Step 4: Feederhouse & Drum Clogging (`Right Shift + B` / `Right Shift + C`)

Overworking a harvester can now choke the feederhouse and threshing drum:

- **Triggers:** Sustained overload (`>=95%`), harvesting above safe moisture without wet calibration relief, thick weed patches, sudden heavy mass surges, or tight high-drag concave settings.
- **3 Progressive States:**
  1. **Warning / Slug (`35%+`):** Audible feeder strain and rising clogging drag penalty on engine power (`+0–16%`) & losses.
  2. **Slip Clutch (`65%–99%`):** Safety slip clutch ratchets (`slipClutch` audio), cutting intake and stopping crop feed (`RShift+B` reverse recommended; optional `Clog Auto-Slowdown (>65%)` setting).
  3. **Hard Blockage (`100%`):** Thresher shuts down immediately and cannot restart until cleared.
- **Clearing Methods:**
  - **Hydraulic Reverse (`Right Shift + B`):** Come to a complete stop inside the cab and hold `Right Shift + B` to reverse the feederhouse and header reels/augers (`Reverse Only` or `Realistic` modes; optionally drops a small cleared straw/biomass pile in front of the cutterbar).
  - **On-Foot Manual Clearing (`Right Shift + C`):** In `Realistic` mode, a 100% hard blockage (or severe jam) requires stepping out near the front of the header and holding `Right Shift + C` until cleared.
  - **AI Workers:** Configurable between `Auto-Recover`, `Manual Assist`, or `Off (AI Immune)`.

| 100% Hard Blockage Alert | On-Foot Header Straw Jam (`RShift+C`) |
|:---:|:---:|
| <img src="docs/images/clogging_jam_alert.png" width="440" alt="Feeder Jam Alert" /> | <img src="docs/images/clogging_onfoot_straw.png" width="440" alt="On-Foot Header Straw Plugging" /> |

*<img src="docs/images/clogging_clearing_bar.png" width="360" alt="Clogging Clear Progress Bar" /> — Live clearing progress bar (`RShift+B` reverse / `RShift+C` manual removal) until feeder congestion drops to `0% CLOG`.*

---

### Step 5: Machine Shop Progression (RHM Electronics Tiers)

When buying or leasing harvesters, select an **RHM Electronics** package:

![RHM Electronics Shop Configuration](docs/images/shop_electronics.png)

| Tier | Package Name | Price | Player Manual Driving | AI Worker & Autopilot Behavior |
|:---:|:---|:---:|:---|:---|
| **1** | **Basic Mechanical** | Free | Base physics & factory baseline variance (~50% ± 8%). Manual calibration only. | **±18% setting variance** (inexperienced helper; higher losses and lower throughput). |
| **2** | **Sensor Kit** | $3,500 | Adds live Yield (`t/ha`), Productivity (`t/h`), and green optimal target guides on sliders. | **±10% setting variance** (moderate competence). |
| **3** | **Yield & Loss Monitor** | $8,500 | Adds live Crop Loss %, Moisture telemetry, and **custom crop profile saving**. | **±4% setting variance** (experienced operator; near zero loss). |
| **4** | **Opti-Harvest AI** | $15,000 | Unlocks one-click **`AI AUTO-CALIB`** button + continuous live moisture auto-trimming (`2.5s` cadence). | **0% flawless factory settings** + live micro-trimming during harvest! |

> 📌 **Contract Machinery:** Leased contract machines spawn in **Tier 1 (Basic Mechanical)**.

---

### Step 6: The Calibration Terminal (`Right Shift + K`)

Open the redesigned touchscreen tablet at any time (even while an AI worker or Courseplay is driving):

![In-Cab Calibration Terminal](docs/images/calibration_terminal.png)

| Well-Calibrated Combine (Green Zone) | Uncalibrated Baseline (High Loss / Drag) |
|:---:|:---:|
| ![GUI Accurate Settings](docs/images/gui_accurate.png) | ![GUI Inaccurate Settings](docs/images/gui_inaccurate.png) |
| *Zero loss (0.0%), optimal green bars, healthy `SEP`/`CLN` status* | *High predicted loss, efficiency penalty, diagnostic warning hints* |

#### Terminal Tabs, Parameters & Hardware Controls:
- **Top Telemetry Gauges & Banners:** Live `ENGINE LOAD`, `EFFICIENCY`, `PREDICTED LOSS`, active threshing architecture badge (`WALKER` / `AXIAL ROTOR` / `HYBRID` / `FORAGE` / `ROOT`), and live `SEP` / `CLN` diagnostic banners (e.g. `TIGHT CONCAVE / HIGH DRAG`, `HIGH AIRFLOW / BLOWOUT LOSS`).
- **ALL Tab Sliders (Grain 5-Param / Root, Forage, Veg, Specialty 3-Param):**
  - `Rotor Speed`, `Concave Clearance`, `Fan Speed`, `Upper Sieve`, `Lower Sieve`, and `Target Engine Load` (`70%–100%`, default `85–88%`).
  - Smooth 1% slider drag or stepped physical clicks (`RPM`, `mm`, `%`).
- **PROFILES Tab & Custom Save Modal:**
  - Click **`SAVE PROFILE`** to open the custom modal with keyboard naming and one-click contextual quick tags (`+ Dry`, `+ Wet`, `+ Combine`, `+ Field`, `+ Load`), stored in `profiles.xml` and synced in MP.
  - **`LOAD PRESET`**, **`RESET TO FACTORY DEFAULTS`**, and **`AI AUTO-CALIB`** (Tier 4).

| Saved Presets Browser (`PROFILES` Tab) | Custom Save Profile Modal & Quick Tags |
|:---:|:---:|
| <img src="docs/images/calibration_profiles.png" width="440" alt="Calibration Tablet Profiles Tab" /> | <img src="docs/images/calibration_save_modal.png" width="440" alt="Save Profile Modal with Quick Tags" /> |

- **13 External Control Actions:** Map `±5%` adjustments for rotor, concave, fan, upper/lower sieves, target engine load, and Tier 4 auto-calib directly to Stream Decks, joysticks, or button boxes!

---

### Step 7: Harvest Records & Fleet Analytics (`Right Shift + J`)

#### Tab 1: Current Field / Job Counter
![Current Field Counter](docs/images/harvest_history_trip.png)
- Tracks field area (`ha`), clean harvested mass (`t`), average yield (`t/ha`), live & session average throughput (`t/h`, `ha/h`), fuel burn (`L`, `L/ha`, `L/t`), engine load, machine wear %, and financial loss value.
- **Quick Reset:** Click **RESET FIELD COUNTER** or hold **Right Shift + R** in the cab for 1.5 seconds.

#### Tab 2: Farm Fields Production Overview
![Farm Fields Overview](docs/images/harvest_history_fields.png)
- **Filter Bar (`All` / `Owned` / `Contracts`)** with farm KPI cards: total acreage, clean tonnage, average yield, field progress %, fuel costs, and net operating margin.
- Automatically groups merged fields into clusters without breaking field totals.

#### Tab 3: Combine Fleet & Seasonal Archive
| Active Fleet Telemetry | Seasonal Historical Operations | Sold Harvesters Archive |
|:---:|:---:|:---:|
| ![Combine Fleet](docs/images/harvest_history_fleet.png) | ![Season History](docs/images/harvest_history_season.png) | ![Sold Harvesters](docs/images/harvest_history_sold.png) |
| *Live wear %, active driver/MP nickname, tank level* | *Seasonal acreage and crop totals archive* | *Historical record of sold/decommissioned units* |

#### Tab 4: Loss Root Causes & Operator Scorecard
![Loss Root Causes & Scorecard](docs/images/harvest_history_root_causes.png)
- Segregates losses across **Speed & Clogging**, **Calibration Settings**, **Moisture & Dew**, **Mechanical Wear**, and **Field Slopes**, assigning an official operator grade (**[A] Optimal**, **[B] Acceptable**, **[C] Deficient**).

---

### Step 8: AI Workers & Autopilot Integration

- **Protect Your Settings (`AI Helper Tuning`):** Set to **`Keep Player Settings`** in `ESC → Game Settings` so hired helpers never overwrite your custom tuning or profiles; or choose **`Always Auto-Tune`** to let helpers apply Tier 1–4 presets automatically.
- **Clogging Safety (`Clogging for AI Helpers`):** Choose `Auto-Recover` (pre-slows and reverses minor jams), `Manual Assist`, or `Off (AI Immune)`.
- **Live Inspection:** Open `Right Shift + K` anytime while an AI worker or Courseplay is harvesting without stopping work.

---

### Step 9: Mod Configuration (`ESC` Menu)

| Simulation Settings (`ESC → Game Settings`) | HUD & Visuals (`ESC → General Settings`) | Audio Settings (`ESC → General Settings`) |
|:---:|:---:|:---:|
| ![Simulation Settings](docs/images/settings_simulation.png) | ![HUD & Visuals Settings](docs/images/settings_visuals.png) | ![Audio Settings](docs/images/settings_audio.png) |
| *Server/Admin physics, governor & clogging rules* | *Personal HUD mode, layout, toggles & units* | *In-cab alert buzzer mode & volume* |

#### ⚙️ Simulation Settings (Server & Host Controlled)
| Setting | Options | Description |
|:---|:---:|:---|
| **Engine Power Limit** | Arcade (200%) / Light (120%) / Realistic (100%) / Hardcore | Scales engine working load demand while keeping authentic horsepower ratings |
| **Crop Loss Penalty** | Off / Normal (100%) / Realistic (200%) | Scales overload and calibration crop losses |
| **Enable Speed Limiter** | ON / OFF | Enables dynamic cruise speed regulation |
| **Speed Governor Mode** | Predictive PI / Tier-Based / Classic | Selects speed governor algorithm (default: **Predictive PI**) |
| **Enable Crop Loss** | ON / OFF | Toggles physical grain loss deductions |
| **AI Helper Tuning** | Keep Player Settings / Always Auto-Tune / Disabled | Controls helper calibration behavior |
| **Mechanical Wear Losses** | ON / OFF | Enables cutterbar knife & rotor wear losses/drag |
| **Slope Losses** | ON / OFF | Enables hillside cascade losses on slopes |
| **Weed Resistance** | ON / OFF | Enables cutterbar and drum weed drag |
| **Moisture Impact** | ON / OFF | Enables moisture drag and separation penalties |
| **Auto-Reset on Field Change** | Smart (Field/Crop) / Crop Change Only / Manual | Controls trip odometer auto-reset behavior |
| **Feeder Clogging Mode** | Off / Reverse Only / Realistic (Reverse + On-Foot) | Controls clogging mechanics and clearing requirements |
| **Clogging Sensitivity** | Low (0.6x) / Standard (1.0x) / High (1.5x) | Scales how quickly feeder blockage accumulates |
| **Clogging Triggers** | Overload Only / All (Load + Moisture & Weeds) | Selects which factors can induce clogging |
| **Clogging for AI Helpers** | Auto-Recover / Manual Assist / Off (AI Immune) | Controls how hired workers handle feeder jams |
| **Drop Pile on Reverse** | ON / OFF | Deposits a small crop swath in front of the header when clearing a jam |
| **Clog Auto-Slowdown (>65%)** | ON / OFF | Automatically reduces speed above 65% clog strain to help prevent a 100% jam |

#### 📊 HUD & Visuals Settings (Personal per Player)
| Setting | Options | Description |
|:---|:---:|:---|
| **Show HUD** | ON / OFF | Master toggle for the telemetry HUD overlay |
| **HUD Display Mode** | Compact (4 Cells) / Yield Monitor (8 Cells) | Chooses compact strip or full 2-row yield monitor |
| **HUD Layout Style** | OEM Modern (Inline) / Precision Card (Header Top) | Selects visual HUD frame style |
| **HUD Metric Toggles** | ON / OFF | Individual toggles for Yield, Load, Speed, Productivity, Loss, and Moisture |
| **Tutorial Hints** | ON / OFF | Contextual onboarding banners and tips |
| **Units** | Metric / Imperial / Bushels | Metric (`km/h, t/ha, t/h`), Imperial (`mph, ton/ac, ton/h`), Bushels (`mph, bu/ac, bu/h`) |

#### 🔊 Audio Settings (Personal per Player)
| Setting | Options | Description |
|:---|:---:|:---|
| **Overload Alarm Buzzer** | Smart (3 Beeps) / Continuous / OFF | In-cab terminal chime when load >95% or loss >4% |
| **Sound Volume** | 0% – 100% | Adjusts warning and clogging sound volume (with live preview beep) |

---

## 🌾 Part III: Supported Machine Types & In-Game Handbook

Realistic Harvesting includes an interactive 11-chapter handbook under `ESC → In-Game Help → Realistic Harvesting`:

![Handbook Categories](docs/images/handbook_categories.png)

### 1. Grain Combines — 5 Parameters
*(Fan Speed · Rotor Speed · Upper Sieve · Lower Sieve · Concave Clearance)*

![Cereal Handbook](docs/images/handbook_crops_cereal.png)

| Crop | Fan Speed (RPM) | Rotor Speed (RPM) | Upper Sieve (mm) | Lower Sieve (mm) | Concave Clearance (mm) |
|:---|:---:|:---:|:---:|:---:|:---:|
| **Wheat / Barley** | 940–980 | 780–820 | 14–15 | 6–8 | 5–7 |
| **Oat** | 730–770 | 680–720 | 14–16 | 6–8 | 5–7 |
| **Corn (Maize)** | 930–970 | 310–350 | 19–21 | 11–13 | 28–32 |
| **Canola (Rapeseed)** | 680–720 | 480–520 | 8–10 | 3–5 | 16–19 |
| **Sunflower** | 730–770 | 340–380 | 17–19 | 9–11 | 23–27 |
| **Soybean** | 960–1000 | 540–580 | 15–17 | 8–10 | 17–19 |
| **Peas / Beans / Pulses** | 980–1020 | 410–450 | 17–19 | 8–10 | 14–16 |
| **Rice & Long Grain Rice** | 1030–1070 | 700–740 | 15–17 | 6–8 | 6–8 |
| **Sorghum** | 1080–1120 | 580–620 | 14–16 | 7–8 | 17–19 |
| **Grass Seed / Poppy / Clover**| 430–470 | 780–820 | 6–8 | 2–4 | 4–6 |

---

### 2. Modded Crops & Custom Maps Auto-Discovery
![Modded Crops Handbook](docs/images/handbook_modded_crops.png)
- **Built-In Presets for 25+ Crops:** Rye, Triticale, Spelt, Buckwheat, Millet, Flax/Linseed, Mustard, Poppy, Hemp, Safflower, Clover, Alfalfa.
- **Dynamic Two-Component Auto-Discovery:** For custom map crops, RHM reads `FruitTypeDesc` / `FillTypeDesc` bulk density, `literPerSqm`, straw yield, and cut height directly from the map XML to calculate authentic threshing energy and Green-Zone calibration targets automatically.

---

### 3. Forage Harvesters, Root Crops, Vegetables & Specialty Machinery
![Specialized Harvesters](docs/images/handbook_specialized_harvesters.png)

- **Forage Harvesters (3 Parameters):** Blower Speed, Chopping Drum, and Feed Rolls — decomposed into 3 physical load stages (18% feed / 62% drum / 20% blower) with swath pickup intake choke physics for heavy grass/hay windrows.
- **Root Harvesters (3 Parameters):** Separation Blower, Cleaning Rollers, Elevator Web — includes subterranean share soil resistance (`7.0 HP/m`) + wet soil adhesion drag relieved by proper turbine tuning.
- **Pod Vegetables (3 Parameters):** Cleaner Fan, Cleaning Beaters, Intake Feeder for Green Beans, Peas, and Spinach (surface cutting without subterranean soil drag).
- **Specialty Harvesters:** Cotton pickers, Sugarcane harvesters, Grapes & Olives straddle harvesters.

---

### 4. Crop Moisture & Diurnal Weather Cycle
![Moisture Rules Handbook](docs/images/handbook_moisture_rules.png)
- Includes diurnal moisture simulation anchored per crop's safe equilibrium threshold (e.g. **14.0%** cereals, **9.0%** canola), or syncs live from external moisture mods.
- Tuning into the **moisture-adapted Green Zone** relieves up to **92%** of wet grain loss and allows harvesting up to **+10%** moisture above baseline without moisture clogging.

---

## 🔗 Part IV: Ecosystem, Mod Compatibility & Diagnostics

- **[Precision Farming (PF)](https://www.farming-simulator.com/mod.php?mod_id=318936):** Native yield scaling across soil/nitrogen zones + zero-gap magnetic HUD docking.
- **[Moisture System](https://www.farming-simulator.com/mod.php?mod_id=354130&title=fs2025):** Live per-crop moisture thresholds, wet biomass drag, and separation penalties.
- **[Realistic Mechanical Systems](https://github.com/Squallqt/FS25_RealisticMechanicalSystems):** Integrates via `RHM_Api.registerWearProvider` so engine condition, thresher wear loss, and dull cutterbars dynamically feed into RHM power and yield calculations.
- **3D Cab Dashboard Bridge (`RHM_DashboardBridge`):** Exposes live `rhm.*` dashboard channels (`load`, `targetLoad`, `moisture`, `flow`, `losses`, `clogging`, etc.) for custom 3D cab displays.
- **Modular Platforms (NEXAT) & Windrow Pickups:** Hierarchy-aware power resolution and zero-cutter-drag swath intake.
- **In-Game Live Diagnostics (`rhmDiag`):** Open via game console (`~`) for real-time telemetry, gate status, governor trace, and focused single-harvester session recording (`modSettings/FS25_RealisticHarvesting/rhm_diag_session.txt`).

---

## ❓ Frequently Asked Questions (FAQ)

**Q: Why does my combine slow down before or right after entering the crop?**  
With **Predictive PI** *(default)*, the look-ahead scanner and lead damper smoothly match ground speed to crop density so load settles onto your Target Engine Load (`Shift+K`) without stalling or spilling grain.

**Q: My header stopped feeding and a buzzer/ratchet sound is playing — what happened?**  
The feederhouse slip clutch (`65%`) tripped or jammed (`100%`). Come to a complete stop and hold **`Right Shift + B`** to reverse the feeder. In `Realistic` clogging mode, a 100% hard jam requires stepping out near the header and holding **`Right Shift + C`**.

**Q: How do I unlock the mouse cursor to move or switch the HUD?**  
Click **Middle Mouse Button (MMB)** while driving (or while `Shift+K` is open) to drag the HUD or click-cycle metrics. Click MMB again to return to driving/camera control.

**Q: How do I reset the field trip counter?**  
Open **Right Shift + J** and click **RESET FIELD COUNTER**, or hold **Right Shift + R** in the cab for 1.5 seconds.

**Q: How do I prevent AI helpers from overwriting my calibration settings?**  
Set **AI Helper Tuning** to **`Keep Player Settings`** in `ESC → Game Settings → Realistic Harvesting`.

**Q: Where can I find the in-game manual?**  
Open `ESC → In-Game Help → Realistic Harvesting` (available in all 27 languages).

---

## 💾 Installation

1. Download the latest release from **[kingmods.net](https://www.kingmods.net/en/fs25/mods/73932/realistic-harvesting)** or GitHub Releases.
2. Place `FS25_RealisticHarvesting.zip` into your `mods` folder (`Documents/My Games/FarmingSimulator2025/mods/`).
3. Enable the mod in the FS25 Mod selection screen.

---

## 👥 Credits & Support

**Created by:** exekx · **Contributors:** Squallqt

- 🌐 **Official Download:** [kingmods.net](https://www.kingmods.net/en/fs25/mods/73932/realistic-harvesting)
- 💬 **Community & Support:** [Discord Server](https://discord.gg/Dc2CvZJqU4)
- 🐛 **Bugs & Suggestions:** [GitHub Issues](https://github.com/exekx/FS25_RealisticHarvesting/issues)

---

### ☕ Support Ongoing Development
If you enjoy the enhanced harvesting physics and want to support further development:

[![Support me on Ko-fi](https://ko-fi.com/img/githubbutton_sm.svg)](https://ko-fi.com/exekx)

---

<div align="center">

**Made with ❤️ for the FS25 Harvesting Community**

</div>
