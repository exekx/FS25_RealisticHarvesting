# Realistic Harvesting — Farming Simulator 25

[![Version](https://img.shields.io/badge/version-1.6.6.0--beta--3-orange?style=for-the-badge&logo=github)](https://github.com/exekx/FS25_RealisticHarvesting)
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
- 🌾 **Recommended Integrations:** [Precision Farming](https://www.farming-simulator.com/mod.php?mod_id=318936) · [Realistic Mechanical Systems](https://github.com/Squallqt/FS25_RealisticMechanicalSystems)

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

### 🌟 Key Feature Highlights (v1.6.6.0-beta-3)

- **3-Layer Moisture, Microclimate & Handheld Probes:** Built-in diurnal & terrain-microclimate moisture engine (`Grain`, `Straw/Dew`, `Soil`) with a unified `+4.0%` 3-zone Yellow -> Red balance, combine hopper & trailer moisture tracking, selectable **`Built-in (RHM)` / `External Sync`** source, and two 3D handheld probes (**`RHM ProGrain M1`** & **`RHM TerraProbe S1`**).
- **3-Mode Speed Governor (`Adaptive (Look-Ahead)`, `By Machine Tier`, `Classic`):** Choose between **Adaptive (Look-Ahead)** (scans up to `9.0 m` ahead including pre-topped root crops, tramline hysteresis with `2.4s` clear-space confirmation, `dLoad/dt` Lead Damper & raw-flow feedforward), **By Machine Tier** (physical bogging `>=94%` on player Tier 1–2; Adaptive on Tier 3–4 & AI), or **Classic**.
- **Equilibrium Feederhouse & Drum Clogging (`Right Shift + B` / `Right Shift + C`):** Sustained overload (`>=95%`), damp crops, heavy weeds, mass surges, and tight calibration progress through **Warning (`35%`)**, **Slip Clutch (`65%`)**, and **Hard Blockage (`100%`)** on a balanced equilibrium curve with hydraulic reverse, on-foot clearing, and custom 2D audio, while AI workers remain immune to clogging.
- **Universal 3D Body Gyroscope (Hillside Leveling):** Tracks real world-space threshing-body `Roll` (`4.0°`) and `Pitch` (`6.5°`) independently of terrain slope — natively supporting auto-leveling, axle-lifting, manual leveling, and rigid combines without wheel lock-in.
- **Redesigned Touchscreen Calibration Tablet (`Right Shift + K`):** High-res tablet frame with radial telemetry gauges, live `SEP` / `CLN` diagnostic banners, `PREDICTED LOSS` with live moisture impact, custom-named saved profiles (`PROFILES` tab with quick tags), and **13 mappable calibration inputs** (`21` total actions) for button boxes.
- **Dual-Mode & Dual-Layout Telemetry HUD (`Right Shift + H`):** Switch between **Compact (4 Cells)** and **Yield Monitor (8 Cells)** with **OEM Modern** or **Precision Card** styles, click-to-cycle metrics, localized `CLOG`/`SLIP`/`JAMMED`/`REV` badges, MMB cursor dragging, and magnetic docking under F1 / Precision Farming.
- **5-Tab Harvest Records & RH Map (`Right Shift + J`):** Fullscreen suite with **Current Trip** (`Right Shift + R`), redesigned **Farm Fields** with in-place **Field Dossier** (straw nesting, contract ownership, lifecycle statuses), **Combine Fleet** (with off-base parked/idle statuses), **Season Analytics** (Loss Root Causes & Scorecard), and the 3-layer **RH Map** (`Surface Moisture`, `Soil Moisture`, `My Fields` with two-phase load-screen prewarming).
- **4-Tier Shop Electronics Progression:** Progress from **Tier 1: Mechanical** through **Tier 4: Auto-Optimize Pro** (one-click **`AUTO-TUNE`** button and live moisture auto-trim).
- **3D Cab Dashboard Bridge (`rhm.*`) & Public Integration API (`RHM_Api`):** Native dashboard channels and read-only telemetry / slope / wear provider hooks (`RHM_Api.registerWearProvider`).
- **Comprehensive 13-Chapter Handbook (`ESC → In-Game Help`) & 27 Languages:** Full in-game guide and UI localized across all 27 FS25 languages (`827` keys per file).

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

- **Top Row:** Engine Load (`%`) with dynamic `CLOG` / `SLIP` / `JAMMED` / `REV` clogging percentage badge, Grain Loss (`%`) with live operator grade (`[A]`–`[D]`) & target threshold, Crop Moisture (`%`), and Weed Density (`%`).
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
1. **Adaptive (Look-Ahead) *(Default)*:** Releases artificial empty-ground speed caps, scans up to **`9.0 m`** ahead of the header for standing crop (including un-topped sugarbeet/potatoes), uses **tramline hysteresis** (`2.4s` clear-space confirmation so brief tramline gaps don't trigger surging/braking), predicts working speed using learned field yield, and applies unlagged raw-flow feedforward + `dLoad/dt` Lead Damper so load settles smoothly onto your `Target Engine Load` setpoint (`70–100%`).
2. **By Machine Tier:** Gives old/basic player combines (**Tier 1–2**) pure mechanical character — no automatic cruise cap below `94%` load, only physical engine bogging at `>=94%`; **Tier 3–4** and **AI workers** use **Adaptive (Look-Ahead)**.
3. **Classic:** Preserves the legacy `5.5 / 3.5 km/h` entry ramp and dual-loop smoothing.

#### Crop Loss, Gyroscope Slope & Alert Physics
1. **Overload Losses:** Safe under `80%` load (`0.0%`), progressive from `80–100%`, steep exponential spill above `100–110%+`.
2. **Calibration & Subsystem Losses:** Misaligned rotor, concave, fan speed, or sieves hurt efficiency (`EFFICIENCY -%`) and increase losses (`PREDICTED LOSS`). Optimal tuning grants up to a **+5.0% speed/efficiency bonus**.
3. **Environmental, Moisture & Mechanical Drag:** Heavy weeds add up to **+15% header** and **+25% drum** resistance; damp crops follow a unified **3-zone `+4.0%` Yellow -> Red** curve (`0.012 / 0.024` drag capped at `+32%`), with moisture-adapted Green Zone tuning mitigating crop loss (`82%` Yellow / `55%` Red) and clogging buildup (`-65%`); the **Universal 3D Body Gyroscope** splits hillside cascade losses into lateral **`Roll` (`4.0°`)** and longitudinal **`Pitch` (`6.5°`, `0.45x`)** while respecting active hillside leveling; knife & rotor wear degrade output and raise fuel draw.
4. **In-Cabin Warning Buzzer:** Terminal chimes trigger inside the cab when **Engine Load > 95%** or **Crop Loss > 4.0%** (`Smart (3 Beeps)` with 18s grace or `Continuous`).

---

### Step 4: Feederhouse & Drum Clogging (`Right Shift + B` / `Right Shift + C`)

Overworking a harvester can now choke the feederhouse and threshing drum:

- **Triggers:** Sustained overload (`>=95%`), harvesting above safe moisture without wet calibration relief, thick weed patches, sudden heavy mass surges, or tight high-drag concave settings.
- **3 Progressive States:**
  1. **Warning / Slug (`35%+`):** Audible feeder strain and rising clogging drag penalty on engine power (`+0–16%`) & losses.
  2. **Slip Clutch (`65%–99%`):** Safety slip clutch ratchets (`slipClutch` audio), cutting intake and stopping crop feed (`RShift+B` reverse recommended; optional `Clog Auto-Slowdown (>65%)` setting).
  3. **Hard Blockage (`100%`):** Thresher shuts down immediately and cannot restart until cleared.
- **Clearing Methods:**
  - **Hydraulic Reverse (`Right Shift + B`):** Come to a complete stop inside the cab and hold `Right Shift + B` to reverse the feederhouse and header reels/augers (`Reverse Only` or `Realistic` modes).
  - **On-Foot Manual Clearing (`Right Shift + C`):** In `Realistic` mode, a 100% hard blockage (or severe jam) requires stepping out near the front of the header and holding `Right Shift + C` until cleared.
  - **AI Workers:** AI workers are immune to clogging so hired helpers do not jam or stall mid-field.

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
| **1** | **Tier 1: Mechanical** | Free | Base physics & factory baseline variance (~50% ± 8%). Manual calibration only. | **±18% setting variance** (inexperienced helper; higher losses and lower throughput). |
| **2** | **Tier 2: Loss Sensors** | $3,500 | Adds live Yield (`t/ha`), Productivity (`t/h`), and green optimal target guides on sliders. | **±10% setting variance** (moderate competence). |
| **3** | **Tier 3: Yield & Moisture Telemetry** | $8,500 | Adds live Crop Loss %, Moisture telemetry, and **custom crop profile saving**. | **±4% setting variance** (experienced operator; near zero loss). |
| **4** | **Tier 4: Auto-Optimize Pro** | $15,000 | Unlocks one-click **`AUTO-TUNE`** button + continuous live moisture auto-trimming (`2.5s` cadence). | **0% flawless factory settings** + live micro-trimming during harvest! |

> 📌 **Contract Machinery:** Leased contract machines spawn in **Tier 1: Mechanical**.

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
  - `Rotor Speed`, `Concave Clearance`, `Fan Speed`, `Upper Sieve`, `Lower Sieve`, and `Target Engine Load` (`70%–100%`, default `90%`).
  - Smooth 1% slider drag or stepped physical clicks (`RPM`, `mm`, `%`).
- **PROFILES Tab & Custom Save Modal:**
  - Click **`SAVE PROFILE`** to open the custom modal with keyboard naming and one-click contextual quick tags (`+ Dry`, `+ Wet`, `+ Combine`, `+ Field`, `+ Load`), stored in `profiles.xml` and synced in MP.
  - **`LOAD PRESET`**, **`RESET TO FACTORY DEFAULTS`**, and **`AUTO-TUNE`** (Tier 4).

| Saved Presets Browser (`PROFILES` Tab) | Custom Save Profile Modal & Quick Tags |
|:---:|:---:|
| <img src="docs/images/calibration_profiles.png" width="440" alt="Calibration Tablet Profiles Tab" /> | <img src="docs/images/calibration_save_modal.png" width="440" alt="Save Profile Modal with Quick Tags" /> |

- **13 Mappable Calibration Inputs (`21` Total Actions):** Bind `±5%` adjustments for rotor, concave, fan, upper/lower sieves, target engine load, and Tier 4 `AUTO-TUNE` directly to Stream Decks, joysticks, or button boxes! (All actions carry the `RH:` prefix in Controls.)

---

### Step 7: Harvest Records & Fleet Analytics (`Right Shift + J`)

#### Tab 1: Current Field / Job Counter
![Current Field Counter](docs/images/harvest_history_trip.png)
- Tracks field area (`ha`), clean harvested mass (`t`), average yield (`t/ha`), live & session average throughput (`t/h`, `ha/h`), fuel burn (`L`, `L/ha`, `L/t`), engine load, machine wear %, and financial loss value.
- **Quick Reset:** Click **RESET FIELD COUNTER** or hold **Right Shift + R** in the cab for 1.5 seconds.

#### Tab 2: Farm Fields & In-Place Field Dossier
![Farm Fields Overview](docs/images/harvest_history_fields.png)
- **Clean Deduplicated Field List (`All` / `Owned` / `Contracts` filters)** with lifecycle statuses (`Ready`, `Growing`, `Withered`, `Tilled / Bare`, `In Progress`, `Harvested`, `Ended`), distinct `[Active Contract]` vs `[Past Contract]` tags, and farm KPI cards.
- **In-Place Field Dossier:** Click any field or merged cluster to inspect nested straw production/collection, operation logs, fuel burn, and net margin without cluttering the main list.

#### Tab 3: Combine Fleet & Seasonal Archive
| Active Fleet Telemetry | Seasonal Historical Operations | Sold Harvesters Archive |
|:---:|:---:|:---:|
| ![Combine Fleet](docs/images/harvest_history_fleet.png) | ![Season History](docs/images/harvest_history_season.png) | ![Sold Harvesters](docs/images/harvest_history_sold.png) |
| *Live wear %, active driver/MP nickname, tank level, parked/idle off-base status* | *Seasonal acreage and crop totals archive* | *Historical record of sold/decommissioned units* |

#### Tab 4: Loss Root Causes & Operator Scorecard
![Loss Root Causes & Scorecard](docs/images/harvest_history_root_causes.png)
- Segregates losses across **Speed & Clogging**, **Calibration Settings**, **Moisture & Dew**, **Mechanical Wear**, and **Field Slopes**, assigning an official operator grade (**[A] Optimal**, **[B] Acceptable**, **[C] Deficient**).

#### Tab 5: RH Map (3-Layer Moisture & Field Inspector)
- Fullscreen interactive map with three switchable layers prewarmed on mission load:
  1. **Surface Moisture:** Dew, rain retention, relief, and slope surface wetness.
  2. **Soil Moisture:** Topsoil wetness gradient across hollows, slopes, and arable zones.
  3. **My Fields:** Ground-truth plowed boundaries of owned parcels, merged clusters, custom plowed plots, and active contracts with hover inspector.

> 💡 **Consistent Closing:** Both **`Right Shift + K`** and **`Right Shift + J`** close cleanly with either their own keybind (toggle) or **`Esc`** (without opening the FS25 pause menu).

---

### Step 8: AI Workers & Autopilot Integration

- **Protect Your Settings (`AI Helper Tuning`):** Set to **`Keep Player Settings`** in `ESC → Game Settings` so hired helpers never overwrite your custom tuning or profiles (and Tier 4 auto-trim respects player-owned settings); or choose **`Always Auto-Tune`** to let helpers apply Tier 1–4 presets automatically, or **`Disabled`**.
- **Weed & Clog Safety:** Toggle **`Weed Speed Protection`** so harvesters gently lower target engine load (up to `-14%`) in dense weeds, while AI workers remain immune to clogging.
- **Live Inspection:** Open `Right Shift + K` anytime while an AI worker or Courseplay is harvesting without stopping work.

---

### Step 9: Mod Configuration (`ESC` Menu)

| Simulation Settings (`ESC → Game Settings`) | HUD & Visuals (`ESC → General Settings`) | Audio Settings (`ESC → General Settings`) |
|:---:|:---:|:---:|
| ![Simulation Settings](docs/images/settings_simulation.png) | ![HUD & Visuals Settings](docs/images/settings_visuals.png) | ![Audio Settings](docs/images/settings_audio.png) |
| *Server/Admin physics, governor & clogging rules* | *Personal HUD mode, layout, toggles & units* | *In-cab alert buzzer mode & volume* |

#### ⚙️ Game Settings (18 Server & Host Controlled Options)
*Grouped into 4 thematic sections: **Physics & Speed**, **Environment & Field Factors**, **Clogging**, and **Controls, AI & Trip**.*

| Setting | Options | Description |
|:---|:---:|:---|
| **Engine Power Limit** | Arcade / Normal / Realistic | Scales engine working load demand while keeping authentic horsepower ratings |
| **Enable Speed Limiter** | Off / On | Enables dynamic cruise speed regulation |
| **Speed Governor Mode** | Adaptive (Look-Ahead) / By Machine Tier / Classic | Selects speed governor algorithm (default: **Adaptive (Look-Ahead)**) |
| **Enable Crop Loss** | Off / On | Toggles physical grain loss deductions |
| **Crop Loss Penalty** | Arcade / Normal / Realistic | Scales overload, moisture, slope, and calibration crop losses (`Realistic` `1.35x` env / `2.0x` overload) |
| **Moisture Impact** | Off / On | Enables 3-layer moisture drag, separation penalties, probes & hopper tracking |
| **Moisture Source** | Built-in (RHM) / External Sync | Uses RHM's built-in microclimate engine or syncs from an external moisture provider |
| **Weed Resistance** | Off / On | Enables cutterbar and drum weed drag |
| **Weed Speed Protection** | Off / On | Gently lowers target engine load (up to -14%) in dense weeds |
| **Slope Losses** | Off / On | Enables 3D body gyroscope hillside cascade losses (`Roll`/`Pitch`) |
| **Mechanical Wear Losses** | Off / On | Enables cutterbar knife & rotor wear losses/drag |
| **Combine Clogging** | Off / Reverse Only / Realistic (Reverse + On-Foot) | Controls clogging mechanics and clearing requirements |
| **Clog Sensitivity** | Low (0.6x) / Standard (1.0x) / High (1.5x) | Scales how quickly feeder blockage accumulates |
| **Clogging Causes** | Overload Only / All (Load + Moisture & Weeds) | Selects which factors can induce clogging |
| **Clog Auto-Slowdown (>65%)** | Off / On | Automatically reduces speed above 65% clog strain to help prevent a 100% jam |
| **AI Helper Tuning** | Keep Player Settings / Always Auto-Tune / Disabled | Controls helper calibration and Tier 4 auto-trim behavior |
| **Independent Header Start** | Off / On | Separates header engagement from combine threshing activation |
| **Auto-Reset on Field Change** | Smart (Field / Crop) / Crop Change Only / Disabled (Manual) | Controls trip odometer auto-reset behavior |

#### 📊 HUD & Visuals Settings (13 Personal Options in General Settings)
*Grouped into 3 thematic sections: **HUD & Visuals**, **Units & Hints**, and **Audio**.*
| Setting | Options | Description |
|:---|:---:|:---|
| **Show HUD** | Off / On | Master toggle for the telemetry HUD overlay |
| **HUD Display Mode** | Compact (4 Cells) / Yield Monitor (8 Cells) | Chooses compact strip or full 2-row yield monitor |
| **HUD Layout Variant** | OEM Modern (Inline) / Precision Card (Header Top) | Selects visual HUD frame style |
| **Show Engine Load** | Off / On | Display engine load percentage in HUD |
| **Show Speed** | Off / On | Display current speed and dynamic governor limit in HUD |
| **Show Crop Loss** | Off / On | Display crop loss percentage in HUD |
| **Show Moisture** | Off / On | Display crop moisture percentage in HUD |
| **Show Yield** | Off / On | Display real-time crop yield (`t/ha` or `bu/ac`) in HUD |
| **Show Productivity** | Off / On | Display throughput (`t/h`) in HUD |
| **Units** | Metric / Imperial / Bushels | Metric (`km/h, t/ha, t/h`), Imperial (`mph, ton/ac, ton/h`), Bushels (`mph, bu/ac, bu/h`) |
| **Tutorial Hints** | Off / On | Contextual onboarding banners and tips |
| **Overload Alarm Buzzer** | Smart (3 Beeps) / Continuous / Off | In-cab terminal chime when load reaches severe overload or high loss |
| **Sound Volume** | 0% – 100% | Adjusts warning and clogging sound volume (with live preview beep) |

---

## 🌾 Part III: Supported Machine Types & In-Game Handbook

Realistic Harvesting includes an interactive **13-chapter handbook** under `ESC → In-Game Help → Realistic Harvesting`:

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

### 4. 3-Layer Moisture, Microclimate & Handheld Field Probes
![Moisture Rules Handbook](docs/images/handbook_moisture_rules.png)
- Built-in **3-layer moisture simulation** (`Grain`, `Straw/Dew`, `Soil`) anchored to each crop's equilibrium limit (e.g. **14.0%** cereals, **9.0%** canola) with elevation/slope/edge microclimate adjustments, or switchable to **`External Sync`**.
- **Two Custom 3D Handheld Probes** (with backlit 3D LCD readouts & custom 2D audio):
  - **`RHM ProGrain M1`:** Grain & standing-crop analyzer (ignores harvested stubble and root crops).
  - **`RHM TerraProbe S1`:** Topsoil probe for root crops/digging drag, plus surface wetness of windrows and bales (filters out non-crop heaps).
- **Hopper & Trailer Tracking:** Grain moisture transfers from combine hoppers into trailers, persists across savegames, and syncs in multiplayer.
- **3-Zone `+4.0%` Balance:** Moisture-adapted Green Zone tuning mitigates wet crop loss (`82%` Yellow / `55%` Red) and slows moisture clogging (`-65%`). Combine moisture sensors update strictly during active crop intake.

---

## 🔗 Part IV: Ecosystem, Mod Compatibility & Diagnostics

- **[Precision Farming (PF)](https://www.farming-simulator.com/mod.php?mod_id=318936):** Native yield scaling across soil/nitrogen zones + zero-gap magnetic HUD docking.
- **[Moisture System](https://www.farming-simulator.com/mod.php?mod_id=354130&title=fs2025):** Optional external moisture source via `Moisture Source = External Sync` (protects `SOIL` and `FORAGE` crop limits from grain-only overrides).
- **[Realistic Mechanical Systems](https://github.com/Squallqt/FS25_RealisticMechanicalSystems):** Integrates via `RHM_Api.registerWearProvider` so engine condition, thresher wear loss, and dull cutterbars dynamically feed into RHM power and yield calculations.
- **3D Cab Dashboard Bridge (`RHM_DashboardBridge`):** Exposes live `rhm.*` dashboard channels (`load`, `targetLoad`, `moisture`, `flow`, `losses`, `clogging`, etc.) for custom 3D cab displays.
- **Modular Platforms (NEXAT) & Windrow Pickups:** Hierarchy-aware power resolution and zero-cutter-drag swath intake.
- **In-Game Live Diagnostics (`rhmDiag`):** Open via game console (`~`) for real-time telemetry, gate status, governor trace, and focused single-harvester session recording (`modSettings/FS25_RealisticHarvesting/rhm_diag_session.txt`).

---

### 🔌 Developer & Modder API (`RHM_Api`)

Realistic Harvesting exposes a global read/integration table (`RHM_Api`, also aliased as `RHM_API`) via `getfenv(0)`. Because FS25 loads mods alphabetically, always access it lazily inside mission lifecycle hooks (`loadMap` / `FSBaseMission.loadMapFinished`) and clean up mission-scoped providers in `deleteMap`.

#### Integrating a Custom External Moisture Provider

Third-party moisture mods can plug directly into RHM's **`ESC → Game Settings → Moisture Source`** switch via `RHM_Api.registerMoistureProvider`:

- **`Built-in (RHM)`:** RHM keeps using its native 3-layer moisture simulation and notifies the player that an external moisture provider is available.
- **`External Sync`:** RHM automatically queries the highest-priority registered provider across combines, HUD, calibration terminal, and handheld probes. **`RH Map` remains strictly RHM's internal terrain/field map** (it shows an external-source status banner without querying external callbacks per pixel).
- **Channel Protection & `ctx.moistureMode`:** Native RHM `SOIL` (root crops / topsoil) and `FORAGE` moisture channels stay protected unless the provider explicitly sets `supportsSoil = true` / `supportsForage = true`. Use `ctx.moistureMode` (`"grain"`, `"soil"`, `"surface"`, `"forage"`, `"windrow"`) to selectively override only the channels/crops your mod models (and supply matching `getCropMoistureLimit` for overridden crops).
- **Multiplayer (Server + Client):** Combine physics, engine load, losses, and clogging run on the server, while handheld probes and UI previews also query providers on clients. Register your provider on both sides (handled automatically by `addModEventListener`).
- **Safe Fallback & Quality Pricing:** At least one supported callback is required; all others are optional. Returning `nil` (or any non-numeric, `NaN`, or infinite value) falls back cleanly to RHM's built-in value for that query. When an external moisture provider is active, RHM automatically suppresses duplicate wet-grain deductions in its elevator quality grading.
- **Direct Errors (No Silent `pcall`):** Provider callbacks are called directly (matching `RHM_Api.registerWearProvider` and `RHM_Api.dispatch`), so any Lua error inside a provider surfaces directly in `log.txt` with the provider's exact file and line number. Invalid registrations are rejected with a warning.

```lua
local myProvider = {
    id = "my_moisture_mod",     -- unique string ID (re-registering same ID replaces it)
    priority = 100,             -- optional, higher wins (default: 100)
    supportsSoil = false,       -- optional, opt in to override SOIL/root channel
    supportsForage = false,     -- optional, opt in to override FORAGE channel

    -- Optional: moisture (%) at world coordinates (x, z).
    -- Values in (0, 1] are treated as fractions (* 100); clamped to 4..92%. nil falls back to RHM.
    -- NOTE: ctx is a reused internal table — do NOT store a reference to ctx across calls!
    -- ctx = { x, z, preferFieldPosition, machineType, isPickup, vehicle, cropName, moistureMode }
    -- ctx.isPickup == true indicates windrow/swath pickup.
    getMoistureAtPosition = function(x, z, cropName, fillTypeIdx, ctx)
        return 15.2 -- or nil
    end,

    -- Optional: moisture (%) for a combine/harvester (takes priority over position).
    getVehicleMoisture = function(vehicle, fillTypeIdx, ctx)
        return 15.2 -- or nil
    end,

    -- Optional: stored moisture (%) for a combine/trailer, bale, or silo placeable.
    -- fillUnitIndex is a numeric unit index for vehicles, or nil for bales/silos/generic queries.
    getObjectMoisture = function(object, fillTypeIdx, fillUnitIndex)
        return 14.8 -- or nil
    end,

    -- Optional: upper safe HARVESTING moisture limit (%) for a crop (clamped to 5..85%).
    -- Return the field-harvesting threshold (e.g. 14.5 wheat, 9.0 canola, 22-25 corn),
    -- NOT the dry-storage threshold used for grain dryers.
    getCropMoistureLimit = function(cropName, fillTypeIdx, ctx)
        return 14.5 -- or nil
    end,

    -- Optional: lower optimal moisture floor (%) before over-dry shatter losses apply.
    -- Clamped to 0..50% (0 disables over-dry loss).
    getCropMoistureMinDry = function(cropName, fillTypeIdx, ctx)
        return 10.5 -- or nil
    end,
}

-- Register safely inside loadMap (works regardless of alphabetical mod load order):
local myRhmBridge = {}
function myRhmBridge:loadMap(name)
    local rhmApi = getfenv(0).RHM_Api
    if rhmApi and rhmApi.registerMoistureProvider then
        rhmApi.registerMoistureProvider("my_moisture_mod", myProvider)
    end
end
function myRhmBridge:deleteMap()
    local rhmApi = getfenv(0).RHM_Api
    if rhmApi and rhmApi.unregisterMoistureProvider then
        rhmApi.unregisterMoistureProvider("my_moisture_mod")
    end
end
addModEventListener(myRhmBridge)
```

#### Key `RHM_Api` Reference

| Function | Description |
|:---|:---|
| `registerMoistureProvider(idOrProvider, provider)` | Register (or replace by ID) an external moisture provider for `External Sync` mode. Returns `ok, providerId`. |
| `unregisterMoistureProvider(idOrProvider)` | Remove a registered moisture provider by ID or table reference. Returns `removed`. |
| `getMoistureProvider()` | Returns `provider, providerId` for the highest-priority API provider, or `nil, nil`. |
| `getActiveMoistureSource()` | Returns `sourceKind` (`"rhm"`, `"api"`, `"global"`, `"grain"`), `providerId`, and `isExternalActive`. |
| `getMoisture(vehicle)` / `getMoistureSnapshot(vehicle, fillType)` | Read active crop moisture (%) or full 3-layer moisture/microclimate snapshot. |
| `getEngineLoad(vehicle)` / `getPowerBreakdown(vehicle)` | Read live engine load (%) and HP distribution (`pTotal`, `effectiveHp`, `pHeader`, `pProcess`, `pSoil`). |
| `getGrainGrade(vehicle)` / `getContainerQuality(vehicle, fillUnitIdx)` | Read tracked crop quality class (`1–4`), trash %, cracked %, moisture %, and price modifier. |
| `registerWearProvider(provider)` | Replace mechanical wear inputs (`getWearLoss`, `getEnginePowerHp`, `getPowerDemandFactor`). |
| `registerEventListener(eventName, callback)` | Subscribe to RHM events (`"onOverload"`, `"onCropChanged"`, `"onSettingsChanged"`). |

---

## ❓ Frequently Asked Questions (FAQ)

**Q: Why does my combine slow down before or right after entering the crop?**  
With **Adaptive (Look-Ahead)** *(default)*, the look-ahead scanner (up to `9.0 m`) and lead damper smoothly match ground speed to crop density so load settles onto your Target Engine Load (`Shift+K`) without stalling or spilling grain. Brief tramline gaps are buffered by tramline hysteresis.

**Q: My header stopped feeding and a buzzer/ratchet sound is playing — what happened?**  
The feederhouse slip clutch (`65%`) tripped or jammed (`100%`). Come to a complete stop and hold **`Right Shift + B`** to reverse the feeder. In `Realistic` clogging mode, a 100% hard jam requires stepping out near the header and holding **`Right Shift + C`**.

**Q: How do I unlock the mouse cursor to move or switch the HUD?**  
Click **Middle Mouse Button (MMB)** while driving (or while `Shift+K` is open) to drag the HUD or click-cycle metrics. Click MMB again to return to driving/camera control.

**Q: How do I reset the field trip counter?**  
Open **Right Shift + J** and click **RESET FIELD COUNTER**, or hold **Right Shift + R** in the cab for 1.5 seconds.

**Q: How do I prevent AI helpers from overwriting my calibration settings?**  
Set **AI Helper Tuning** to **`Keep Player Settings`** in `ESC → Game Settings → Realistic Harvesting`.

**Q: Can I use an external moisture mod alongside Realistic Harvesting?**  
Yes. Set **Moisture Source** in `ESC → Game Settings → Realistic Harvesting` to **`External Sync`** to pull grain moisture from an external provider while keeping RHM's built-in `SOIL` and `FORAGE` moisture limits intact. Otherwise leave it on **`Built-in (RHM)`**.

**Q: Which handheld moisture probe should I use?**  
Use **`RHM ProGrain M1`** for grain and standing crops (ignores harvested stubble and root crops). Use **`RHM TerraProbe S1`** for topsoil moisture on root-crop fields as well as surface wetness of windrows and bales.

**Q: Where can I find the in-game manual?**  
Open `ESC → In-Game Help → Realistic Harvesting` (13 chapters, available in all 27 languages).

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
