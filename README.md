# Realistic Harvesting — Farming Simulator 25

[![Version](https://img.shields.io/badge/version-1.6.6.0--beta--5-orange?style=for-the-badge&logo=github)](https://github.com/exekx/FS25_RealisticHarvesting)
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
In base Farming Simulator 25, combines behave like arcade mowers. You can mount a 14-meter cutterbar onto an underpowered harvester, set cruise control to 10–12 km/h through fertilized dense wheat, and harvest with zero engine bog-down, zero calibration trade-offs, zero grain quality grading, zero feeder plugging, and zero grain loss.

### The Realistic Harvesting Solution
**Realistic Harvesting** rebuilds combine harvesting physics from the ground up using a **two-component biomass power-balance engine** derived directly from live FS25 `FruitTypeDesc` & `FillTypeDesc` data and ASABE standards:

$$P_{total} = P_{base} + P_{header}(v) + P_{process} + P_{soil}$$

1. **$P_{base}$ — Parasitic Mechanical Friction (~8–10% HP):** Driveline drag, hydraulic pumps, and empty rotor/chopper inertia differentiated across straw walker, axial rotor, hybrid APS, forage, and root harvesters.
2. **$P_{header}(v)$ — Cutting & Ingestion Drag:** PTO demand pulled from cutter specs and working width, scaling with ground speed ($v$), mechanical knife wear, and live weed canopy resistance.
3. **$P_{process}$ — Two-Component Biomass Processing ($\dot{m} \times E_{spec}$):** Energy required to thresh grain, chop straw/MOG, lift and separate root biomass, or compress/chop/blow silage forage — scaling with real mass flow (t/h), moisture content, weed drum wrapping, tailings return load, clogging mat drag, and calibration efficiency.
4. **$P_{soil}$ — Root Digging & Wet Soil Adhesion:** Root harvesters lifting subterranean crops (potatoes, sugar beets, carrots, parsnips, onions) incur active digging drag ($7.0\text{ HP/m}$ + wet soil adhesion), while surface vegetables (beans, peas, spinach) bypass soil cutting resistance.

When engine demand climbs toward capacity, the speed governor smoothly regulates cruise speed to maintain your target engine load. Push too hard without the limiter, ignore severe moisture/weed conditions, or run poorly calibrated sieves — and you suffer **physical grain loss**, **lower elevator quality grades**, **in-cab acoustic warnings**, and **progressive feederhouse clogging**.

![Gameplay Action](docs/images/gameplay.png)
*Authentic field operation: the harvester dynamically regulates speed based on crop biomass, engine load, terrain, and machine calibration.*

---

### 🌟 Key Feature Highlights (v1.6.6.0-beta-5)

- **Coupled 2-Stage Calibration Physics & 4-Tab OEM Terminal (`Right Shift + K`):** Asymmetric separation/cleaning & **tailings return load** physics across `grain`, `root`, `grape`/`olive`, `forage`, and `cotton` — replacing artificial green slider boxes with genuine directional trade-offs and subtle factory **`Base`** ticks inside a unified **4-tab OEM Terminal** (`Harvest` / `Settings` / `Systems` / `Profiles`), complete with built-in read-only **`[FACTORY]`** presets, `Factory Reset`, Tier 3+ live directional **`▲`/`▼` Advisor**, Tier 4 **Harvest Strategies** (`Balanced` / `Quality` / `Max Output`), optional **`Auto-Trim`** & **`Anti-Slug`**, and one-click **`AUTO-TUNE`**.
- **End-to-End Crop Quality & Elevator Grading (`Class 1`–`4`):** Volume-weighted tracking of Trash / Dirt Tare / Leaves, Cracked / Bruised %, and Moisture from combine hoppers through trailers, farm silos/extensions, trains, and selling stations (`+5%` / `0%` / `-8%` / `-16%` price modifiers in `Full (Pricing)` mode, plus `Analytics Only` and `Off`). Protected by 3-layer contract shielding and zero double-penalization with external moisture providers.
- **3-Layer Moisture, Microclimate, Handheld Probes & Official External API:** Built-in diurnal & terrain-microclimate moisture engine (`Grain`, `Straw/Dew`, `Soil`) with a unified `+4.0%` 3-zone balance, selectable **`Built-in (RH)` / `External Sync`** source, two 3D handheld probes (**`RH ProGrain M1`** & **`RH TerraProbe S1`**) featuring **container quality inspection** and **persistent multi-crop silo scanning** (`< N / M >`), and an official **`RH_Api.registerMoistureProvider`** developer interface.
- **2-Mode Speed Governor + Unloading Auger Load:** Choose between **Adaptive (Look-Ahead)** (scans up to `9.0 m` ahead including pre-topped root crops, tramline hysteresis with `2.4s` clear-space confirmation, `dLoad/dt` Lead Damper & raw-flow feedforward) and **By Machine Tier** — paired with realistic **Unloading Auger Load** (`~7–10%` engine load when unloading on the go).
- **Equilibrium Feederhouse & Drum Clogging (`Right Shift + B` / `Right Shift + C`):** Rebalanced realistic time-to-jam progression — pure overload deadband raised to **`>=103%`** (nominal `100%` calibrated harvesting stays clean at `0%/s`), plus damp crops, heavy weeds, mass surges, and tight calibration progressing through **Warning (`35%`)**, **Slip Clutch (`65%`)**, and **Hard Blockage (`100%`)** with **reverse header/feeder animations & native full-width crop/dust visuals (`RH_CutterReverseEffect`)**, on-foot clearing, Tier 4 `Anti-Slug` throttling, and custom 2D audio, while AI workers remain immune.
- **Universal 3D Body Gyroscope (Hillside Leveling):** Tracks real world-space threshing-body `Roll` (`4.0°`) and `Pitch` (`6.5°`) independently of terrain slope — natively supporting auto-leveling, axle-lifting, manual leveling, and rigid combines without wheel lock-in.
- **Dual-Mode & Dual-Layout Telemetry HUD (`Right Shift + H`):** Switch between **Compact (4 Cells)** and **Yield Monitor (8 Cells)** with **OEM Modern** or **Precision Card** styles, bold **`REALISTIC HARVESTING`** + live version header strip, configurable **`Sensor Progression`**, click-to-cycle metrics, localized `CLOG`/`SLIP`/`JAMMED`/`REV` badges, MMB cursor dragging, and magnetic docking under F1 / Precision Farming.
- **5-Tab Harvest Records & RH Map (`Right Shift + J`):** Fullscreen suite with a shared top-right brand & version badge: **Current Trip** (`Right Shift + R`), redesigned **Farm Fields** with in-place **Field Dossier**, **Combine Fleet**, **Season Analytics** (Loss Root Causes, Scorecard & seasonal **Quality / Elevator Balance**), and the 3-layer **RH Map** powered by an **8-bit (`255`-bin) adaptive GPU LUT** (`Surface Moisture`, `Soil Moisture`, `My Fields` with uniform `2 m` borders and contract auto-rescans).
- **4-Tier Price-Scaled Electronics Progression:** Shop & workshop electronics tiers (`Realistic Harvesting Systems`) scaled to combine price (`Free` up to `~8.0%`), with price/class-weighted spawning on leased contract combines and multi-tier AI helper variance.
- **3D Cab Dashboard Bridge (`rh.*`) & Public Integration API (`RH_Api`):** Native `vehicle.rh.dashboards` channels plus read-only telemetry, quality, slope, wear provider (`RH_Api.registerWearProvider`), and moisture provider (`RH_Api.registerMoistureProvider`) hooks *(legacy `RHM_Api` / `RHM_API` / `RH_API` aliases preserved)*.
- **Comprehensive 14-Chapter Handbook (`ESC → In-Game Help`) & 27 Languages:** Full in-game guide (including Chapter 14: Grain Quality & Elevator Grading) localized across all 27 FS25 languages (**`832` keys per file**).

---

## 🎮 Part II: Player's Mini-Guide (How to Play)

### Step 1: Quick Start (Your First 5 Minutes)
1. **Purchase or lease a combine** in the shop and choose a **Realistic Harvesting Systems** package (`Tier 1–4`).
2. Enter the cabin, turn on the combine, lower the header, and drive into the crop.
3. The **telemetry HUD** appears automatically in the top-left corner (docked beneath Precision Farming or the F1 help box).
4. **Watch the Engine Load indicator:**
   - 🟢 **Under 80% (Green):** Safe zone — **0.0% overload loss**.
   - 🟡 **80% – 95% (Yellow):** High throughput — minor operational losses (~0.5–2%).
   - 🔴 **Above 95% (Red Alert):** Critical overload! Speed slows down (if limiter is active), sustained overload **`>=103%`** begins accumulating feeder clogging, and in-cabin terminal chimes sound at **`>=105%` load** (or **`>=5.0%` loss** with Tier 2+ sensors).
5. **Key Controls:**
   - **Middle Mouse Button (`MMB`):** Toggle in-cab mouse cursor to drag the HUD or click-cycle HUD cells.
   - **`Right Shift + K`:** Open / close the **Combine Calibration Terminal** (4-tab OEM Terminal).
   - **`Right Shift + J`:** Open / close **Harvest Records & Fleet Analytics**.
   - **`Right Shift + H`:** Show / hide the telemetry HUD.
   - **`Right Shift + R`:** Hold 1.5s in cab for quick Trip Counter reset.
   - **`Right Shift + B`:** Stop completely and hold in cab to reverse a slipped/clogged feederhouse.
   - **`Right Shift + C`:** Hold on foot near the cutterbar to manually clear a 100% hard blockage (Realistic clogging mode).

---

### Step 2: Reading & Customizing the Telemetry HUD

The HUD displays a bold **`REALISTIC HARVESTING`** + live version header strip (draggable by the header without cycling cells) and supports **Compact (4-Cell)** mode and an expanded **Yield Monitor (8-Cell)** mode (live mass flow `kg/s`, session average yield `t/ha`, field progress `%`, clean mass odometer `t`), switchable in `ESC → General Settings` together with **OEM Modern** or **Precision Card** layouts and magnetic docking directly beneath the FS25 Control Group.

Under `ESC → Game Settings → Sensor Progression`, choose **`Realistic Progression`** (default — Tier 1 combines show `--%` for gated loss/moisture/yield/weed sensors until upgraded) or **`Free Telemetry`** (keeps all HUD readouts visible while tiers still govern calibration guides, AI variance, and automation).

| Yield Monitor (8-Cell Active Harvest) | Clog Warning & Slip-Clutch Telemetry | Magnetic Dock Under Control Group |
|:---:|:---:|:---:|
| <img src="docs/images/hud_yield_monitor.png" width="320" alt="8-Cell Yield Monitor HUD" /> | <img src="docs/images/hud_yield_monitor_clog.png" width="320" alt="8-Cell HUD Clogging Warning" /> | <img src="docs/images/hud_docked.png" width="240" alt="HUD Docked Under Control Group" /> |

- **Top Row:** Engine Load (`%`) with dynamic `CLOG` / `SLIP` / `JAMMED` / `REV` clogging percentage badge, Grain Loss (`%`) with live operator grade (`[A]`–`[D]`) & target threshold, Crop Moisture (`%`), and Weed Density (`%`).
- **Bottom Row (Yield Monitor 8-Cell):** Real-time throughput (`kg/s`), running yield (`t/ha`), current field worked area & `%` complete, and net harvested crop mass (`t`).
- **Moveable:** Click **Middle Mouse Button (`MMB`)** to drag the HUD anywhere on screen by its header or background, or snap it back beneath the F1 / Precision Farming box.

#### Core HUD Metrics:
| Metric | Behavior |
|:---|:---|
| **Engine Load %** | Mechanical engine demand (`0–100%+`) with adaptive stress bar (white → yellow → pulsing red). |
| **Crop Loss % / Speed** | **Loss View:** Live throughput/settings/moisture/wear/slope loss % alongside predicted calibration target (`0.0%` at idle).<br>**Speed View:** Current ground speed alongside active dynamic governor speed limit (`6.4 / 6.5 km/h`). *(Click cell to toggle)* |
| **Weed Density / Moisture** | **Weed View:** Live weed density across the cutterbar (`%`), adding header and drum resistance.<br>**Moisture View:** Crop moisture `%` with diurnal/weather impact. *(Click cell to toggle)* |
| **Yield / Work Rate / TPH** | Click-to-cycle between swath yield (`t/ha` or `bu/ac`), live/session average acreage rate (`ha/h` or `ac/h`), and mass throughput (`t/h`). |

> 💡 **Interactive HUD Controls:** Click **MMB** inside the cab (even while `Right Shift + K` is open!) to click-cycle cells or drag the HUD. Dragging near the top-left F1 / Precision Farming box magnetically snaps it cleanly back into place.

---

### Step 3: Speed Governor Modes, Unloading Load & Crop Loss Physics

#### 2 Selectable Speed Governor Algorithms (`ESC → Game Settings`)
1. **Adaptive (Look-Ahead) *(Default)*:** Releases artificial empty-ground speed caps, scans up to **`9.0 m`** ahead of the header for standing crop (including un-topped sugarbeet/potatoes), uses **tramline hysteresis** (`2.4s` clear-space confirmation so brief tramline gaps don't trigger surging/braking), predicts working speed using learned field yield, and applies unlagged raw-flow feedforward + `dLoad/dt` Lead Damper so load settles smoothly onto your `Target Engine Load` setpoint (`70–100%`).
2. **By Machine Tier:** Gives old/basic player combines (**Tier 1–2**) pure mechanical character — no automatic cruise cap below `94%` load, only physical engine bogging at `>=94%`; **Tier 3–4** and **AI workers** use **Adaptive (Look-Ahead)**.

#### Unloading Auger Load (`ESC → Game Settings`)
- When **`Unloading Auger Load`** is enabled (default ON), engaging the unloading auger or conveyor on the go adds realistic mechanical PTO demand (**~7–10% engine load**), gently reducing working speed while discharging into a grain cart or trailer.

#### Crop Loss, Coupled Calibration, Gyroscope Slope & Alert Physics
1. **Overload Losses:** Safe under `80%` load (`0.0%`), progressive from `80–100%`, steep exponential spill above `100–110%+`.
2. **Coupled 2-Stage Calibration Losses:** Misaligned rotor, concave/feeder, fan speed, or upper/lower sieves shift the real balance between **separation loss**, **cleaning loss**, **tailings recirculation**, **cracked/damaged grain**, and processing power draw ($P_{process}$). Well-balanced settings unlock speed/efficiency bonuses and cleaner bunker grades.
3. **Environmental, Moisture & Mechanical Drag:** Heavy weeds add up to **+15% header** and **+25% drum** resistance; damp crops follow a unified **3-zone `+4.0%` Yellow -> Red** curve (`0.012 / 0.024` drag capped at `+32%`) — adapting rotor/concave/airflow/sieve tuning mitigates wet crop losses and clogging buildup; the **Universal 3D Body Gyroscope** splits hillside cascade losses into lateral **`Roll` (`4.0°`)** and longitudinal **`Pitch` (`6.5°`, `0.45x`)** while respecting active hillside leveling; knife & rotor wear degrade output and raise fuel draw.
4. **In-Cabin Warning Buzzer:** Terminal chimes trigger inside the cab when **Engine Load >= 105%** or **Crop Loss >= 5.0%** (with Tier 2+ loss sensors, or always under `Free Telemetry`), resetting below `100%` load and `< 4.0%` loss (`Smart (3 Beeps)` with 18s pause reminder or `Continuous` every 2.4s).

---

### Step 4: Feederhouse & Drum Clogging (`Right Shift + B` / `Right Shift + C`)

Overworking a harvester can choke the feederhouse and threshing drum:

- **Triggers:** Sustained engine overload (**`>=103%`** deadband — calibrated nominal `100%` stays clean at `0%/s`), harvesting above safe moisture without wet calibration relief, thick weed patches, sudden heavy mass surges, or tight high-drag concave settings.
- **3 Progressive States:**
  1. **Warning / Slug (`35%+`):** Audible feeder strain and rising clogging drag penalty on engine power (`+0–16%`) & losses.
  2. **Slip Clutch (`65%–99%`):** Safety slip clutch ratchets (`slipClutch` audio), cutting intake and stopping crop feed (`RShift+B` reverse recommended; optional `Clog Auto-Slowdown (>65%)` setting, plus Tier 4 proactive **`Anti-Slug`** throttling inside the OEM Terminal).
  3. **Hard Blockage (`100%`):** Thresher shuts down immediately and cannot restart until cleared.
- **Clearing Methods:**
  - **Hydraulic Reverse (`Right Shift + B`):** Come to a complete stop inside the cab and hold `Right Shift + B` to reverse header reels, augers, intake drums, and combine feeder chains (excluding reciprocating knives). Live jammed headers reverse full-width crop flow with exact growth state, while empty-table partial reverse emits clean dust particles (`RH_CutterReverseEffect`).
  - **On-Foot Manual Clearing (`Right Shift + C`):** In `Realistic` mode, a 100% hard blockage requires stepping out near the front of the header and holding `Right Shift + C` until cleared.
  - **AI Workers:** AI workers are immune to clogging so hired helpers do not jam or stall mid-field.

| 100% Hard Blockage Alert | On-Foot Header Straw Jam (`RShift+C`) |
|:---:|:---:|
| <img src="docs/images/clogging_jam_alert.png" width="440" alt="Feeder Jam Alert" /> | <img src="docs/images/clogging_onfoot_straw.png" width="440" alt="On-Foot Header Straw Plugging" /> |

*<img src="docs/images/clogging_clearing_bar.png" width="360" alt="Clogging Clear Progress Bar" /> — Live clearing progress bar (`RShift+B` reverse / `RShift+C` manual removal) until feeder congestion drops to `0% CLOG`.*

---

### Step 5: Machine Shop Progression (Realistic Harvesting Systems)

When buying or leasing harvesters, select a **Realistic Harvesting Systems** package. Upgrade prices scale dynamically with each combine's base store price:

![Realistic Harvesting Systems Shop Configuration](docs/images/shop_electronics.png)

| Tier | Package Name | Dynamic Price | Player Capabilities & Telemetry | AI Worker Behavior |
|:---:|:---|:---:|:---|:---|
| **1** | **Tier 1: Mechanical** | Free | Purely mechanical gauges; manual RPM/mm calibration & built-in **`[FACTORY]`** presets. Under `Realistic Progression`, gated HUD sensors show `--%`. | **±10% setting variance** (inexperienced helper; higher losses and lower throughput). |
| **2** | **Tier 2: Loss Sensors** | ~2.0% (`$3,000–$12,000`) | Unlocks live **Loss & Quality Monitor** (`SEP` / `CLN` / `TAILINGS`, Bunker Quality **Class 1–4**, Trash % & Cracked %), early clog telemetry, and **custom Profile saving**. | **±6% setting variance** (moderate competence). |
| **3** | **Tier 3: Yield & Moisture Telemetry** | ~4.5% (`$7,500–$28,000`) | Adds live optical **Moisture**, **Yield**, **Flow** & **Weed** telemetry, OEM **Systems** diagnostic tab, and live directional **`▲`/`▼` Advisor** hints. | **±2% setting variance** (experienced operator; near zero loss). |
| **4** | **Tier 4: Auto-Optimize Pro** | ~8.0% (`$14,000–$55,000`) | Unlocks **`Balanced` / `Quality` / `Max Output`** strategies, optional **`Auto-Trim`** (`~2.5s` EMA micro-trimming, OFF by default), optional **`Anti-Slug`** (proactive clog throttling, OFF by default), and one-click **`AUTO-TUNE`**. | **0% flawless optimal settings** + live micro-trimming during harvest! |

> 📌 **Contract Machinery:** Leased contract combines spawn natively with a realistic **price/class-weighted Tier 1–4 electronics package**.

---

### Step 6: The Calibration Terminal (`Right Shift + K`)

Open the unified **4-tab OEM Calibration Terminal** (`802×640`: `Harvest`, `Settings`, `Systems`, `Profiles`) anytime inside a combine (even while an AI worker or Courseplay is harvesting). It carries a bold **`REALISTIC HARVESTING`** + live version header strip, supports dragging & magnetic docking, and closes cleanly via **`Right Shift + K`** or **`Esc`** (without opening the FS25 pause menu).

![In-Cab Calibration Terminal — Harvest Tab](docs/images/calibration_terminal.png)

| Tab 2: Settings, Tailings & Quality Grade | Tab 3: Systems (Moisture, Power Split & Gyro) |
|:---:|:---:|
| ![OEM Terminal Settings Tab](docs/images/calibration_settings.png) | ![OEM Terminal Systems Tab](docs/images/calibration_systems.png) |
| *Coupled sliders with `Base` ticks, `SEP`/`CLN`/`TAILINGS` & Class 1–4 card* | *3-layer moisture scale, HP power breakdown & 3D `AUTO-LEVEL` gyroscope* |

#### Coupled 2-Stage Physics (No Artificial Green Zones)
Static green slider boxes have been replaced by **real coupled, asymmetric physics** and subtle neutral factory **`Base`** reference ticks:
- **Grain Stage 1 (Threshing & Separation):** `Rotor Speed` ↔ `Concave Clearance` (`Feeder`). Higher rotor speed or tighter concave improves detachment in tough crops but crushes straw, raises $P_{process}$, and increases **cracked grain %**. Too loose leaves unthreshed ears and spikes separation loss.
- **Grain Stage 2 (Cleaning & Tailings Return):** `Fan Speed` ↔ `Upper Sieve` ↔ `Lower Sieve`. Opening the upper chaffer cuts rear loss but sends excess MOG and unthreshed heads into the **tailings return elevator (`0–100%`)**, increasing drag and risking shoe overload. Over-blowing ejects light seeds (canola, oats, grass); under-blowing compacts chaff and contaminates the bunker sample.
- **Specialized Machines (3 Parameters):** Coupled models for **Root** (excluding sugarcane from quality grading), **Forage**, **Pod Vegetables**, **Cotton**, and **Grapes / Olives**.

#### OEM Terminal — 4 Tabs Breakdown
1. **`Harvest` Tab:** Live engine load, throughput, ground speed / governor limit, clogging gauge, **Tier 4 Strategy selector** (`Balanced` / `Quality` / `Max Output`), optional **`Auto-Trim`** and **`Anti-Slug`** toggles (both OFF by default), and one-click **`AUTO-TUNE`**.
2. **`Settings` Tab:** Coupled parameter sliders with subtle **`Base`** ticks, rounded **`SEP` / `CLN` / `TAILINGS`** capsule monitor bars, **Bunker Quality Card** (live **Class 1–4**, Trash/Dirt/Leaves %, Cracked/Bruised %, and elevator price modifier — hiding `%` modifiers in `Analytics Only` mode), **Tier 3+ live directional `▲`/`▼` Advisor** pill pinpointing the best adjustment, and **`Factory Reset`**.
3. **`Systems` Tab *(Tier 3+)*:** 3-layer moisture gauges & 18-hour drying window forecast, live **Power Split** (`Base` / `Header` / `Threshing` / `Chopper` / `Soil`) + fuel rate (`L/h`), **3D Body Gyroscope** (`Roll` / `Pitch` & `AUTO-LEVEL` badge), live weed density, and header/thresher wear %.
4. **`Profiles` Tab:** Built-in read-only **`[FACTORY]`** starting presets auto-generated for all compatible vanilla and modded map crops (**loadable from Tier 1**), plus custom user-saved profiles (**Tier 2+**, stored in `profiles.xml` & MP-synced).

| Saved Presets Browser (`PROFILES` Tab) | Custom Save Profile Modal & Quick Tags |
|:---:|:---:|
| <img src="docs/images/calibration_profiles.png" width="440" alt="Calibration Tablet Profiles Tab" /> | <img src="docs/images/calibration_save_modal.png" width="440" alt="Save Profile Modal with Quick Tags" /> |

- **13 Mappable Calibration Inputs (`21` Total Actions):** Bind `±5%` adjustments for rotor, concave, fan, upper/lower sieves, target engine load, and Tier 4 `AUTO-TUNE` directly to Stream Decks, joysticks, or button boxes! (All actions carry the `RH:` prefix in Controls.)

---

### Step 7: Crop Quality & Elevator Grading (`Class 1`–`4`)

Every compatible crop is scored dynamically as it enters the combine hopper and tracked end-to-end across your farm's logistics chain. Set **`Crop Quality & Grades`** in `ESC → Game Settings` to **`Full (Pricing)`** *(default)*, **`Analytics Only`** (tracks grades without price changes), or **`Off`**.

#### Quality Classes & Elevator Tariffs
| Class | Price Modifier (`Full`) | Impurity (Trash / Dirt / Leaves) | Damage (Cracked / Bruised) | Excess Moisture (Above Limit) |
|:---:|:---:|:---:|:---:|:---:|
| **Class 1 (Premium)** | **`+5%`** | `<= 1.8%` | `<= 2.2%` | `<= 0.5%` |
| **Class 2 (Standard)** | **`0%`** | `<= 3.8%` | `<= 4.8%` | `<= 2.5%` |
| **Class 3 (Substandard)** | **`-8%`** | `<= 7.0%` | `<= 9.0%` | `<= 5.5%` |
| **Class 4 (Feed / Reject)** | **`-16%`** | `> 7.0%` | `> 9.0%` | `> 5.5%` |

- **Adaptive Crop Metrics:**
  - **Grain Crops:** `Trash %` + `Cracked %` + Moisture excess.
  - **Root Crops** *(potatoes, sugar beets, carrots, parsnips, onions — excludes sugarcane)*: `Dirt Tare %` + `Bruised %` (moisture ignored at sale).
  - **Grapes & Olives:** `Leaves %` + `Bruised %`.
  - **Forage, Cotton, Sugarcane & Processed Factory Goods** *(flour, dried/cleaned grain, cut sugarbeet, pellets, etc.)*: cleanly report **`N/A`** and are excluded from grading.
- **Volume-Weighted Chain Blending:** Tracked per vehicle compartment (`uniqueId#fillUnitIndex`) and per placeable storage/silo extension (`placeableUniqueId`), persisted in `realisticHarvestingData.xml` and replicated in multiplayer. Mixing Class 1 and Class 3 loads produces an exact volume-weighted average. Purchased/untracked commercial fills default to baseline **Class 2** (`2.5%` impurity / `2.8%` damage) to prevent buy/sell exploits.
- **Elevator Receipts & Protections:** Selling owned crops in `Full (Pricing)` mode triggers a debounced elevator receipt notification with dedicated bonus/penalty finance lines (also logged in **`Shift+J` Season Analytics**). Active **contract deliveries** are protected by 3 layers (no unexpected bonuses/penalties), and when an **external moisture provider** is active, RH suppresses its own wet-grain moisture deduction to avoid double-penalizing.

---

### Step 8: Harvest Records & Fleet Analytics (`Right Shift + J`)

All 5 fullscreen tabs share a top-right **`REALISTIC HARVESTING` + live version** brand badge and close cleanly with **`Right Shift + J`** or **`Esc`**.

#### Tab 1: Current Field / Job Counter
![Current Field Counter](docs/images/harvest_history_trip.png)
- Tracks field area (`ha`), clean harvested mass (`t`), average yield (`t/ha`), live & session average throughput (`t/h`, `ha/h`), fuel burn (`L`, `L/ha`, `L/t`), engine load, machine wear %, crop quality summary, and financial loss value.
- **Quick Reset:** Click **RESET FIELD COUNTER** or hold **Right Shift + R** in the cab for 1.5 seconds.

#### Tab 2: Farm Fields & In-Place Field Dossier
![Farm Fields Overview](docs/images/harvest_history_fields.png)
- **Clean Deduplicated Field List (`All` / `Owned` / `Contracts` filters)** with lifecycle statuses (`Ready`, `Growing`, `Withered`, `Tilled / Bare`, `In Progress`, `Harvested`, `Ended`), distinct `[Active Contract]` vs `[Past Contract]` tags, and farm KPI cards.
- **In-Place Field Dossier:** Click any field or merged cluster to inspect nested straw production/collection, crop quality aggregates, operation logs, fuel burn, and net margin.

#### Tab 3: Combine Fleet & Seasonal Archive
| Active Fleet Telemetry | Seasonal Historical Operations | Sold Harvesters Archive |
|:---:|:---:|:---:|
| ![Combine Fleet](docs/images/harvest_history_fleet.png) | ![Season History](docs/images/harvest_history_season.png) | ![Sold Harvesters](docs/images/harvest_history_sold.png) |
| *Live wear %, active driver/MP nickname, tank level, parked/idle off-base status* | *Seasonal acreage and crop totals archive* | *Historical record of sold/decommissioned units* |

#### Tab 4: Loss Root Causes, Quality & Operator Scorecard
![Loss Root Causes & Scorecard](docs/images/harvest_history_root_causes.png)
- Segregates losses across **Speed & Clogging**, **Calibration Settings**, **Moisture & Dew**, **Mechanical Wear**, and **Field Slopes**, tracks **seasonal crop quality & net elevator bonus/deduction balance**, and assigns an official operator grade (**[A] Optimal**, **[B] Acceptable**, **[C] Deficient**).

#### Tab 5: RH Map (3-Layer Moisture & Field Inspector)
- Fullscreen interactive map powered by an **8-bit (`255`-bin) adaptive GPU LUT** (`0` idle CPU/GPU cost when closed, live `500 ms` updates while open) with three switchable layers prewarmed on mission load:
  1. **Surface Moisture:** Dew, rain retention, relief, and slope surface wetness.
  2. **Soil Moisture:** Topsoil wetness gradient across hollows, slopes, and arable zones.
  3. **My Fields:** Ground-truth plowed boundaries with **uniform `2 m` borders** across owned parcels, merged clusters, custom plowed plots, and active contracts with hover inspector and automatic background rescans when contracts change.

| Surface Moisture (GPU LUT) | Soil Moisture (GPU LUT) | My Fields (Uniform 2m Borders) |
|:---:|:---:|:---:|
| ![RH Map Surface Moisture](docs/images/rh_map_surface.png) | ![RH Map Soil Moisture](docs/images/rh_map_soil.png) | ![RH Map My Fields](docs/images/rh_map_fields.png) |

---

### Step 9: AI Workers & Autopilot Integration

- **Protect Your Settings (`AI Helper Tuning`):** Set to **`Keep Player Settings`** in `ESC → Game Settings` so hired helpers never overwrite your custom tuning or profiles (and Tier 4 auto-trim respects player-owned settings); or choose **`Always Auto-Tune`** to let helpers apply Tier 1–4 presets automatically, or **`Disabled`**.
- **Weed & Clog Safety:** Toggle **`Weed Speed Protection`** so harvesters gently lower target engine load (up to `-14%`) in dense weeds, while AI workers remain immune to clogging.
- **Live Inspection:** Open `Right Shift + K` anytime while an AI worker or Courseplay is harvesting without stopping work.

---

### Step 10: Mod Configuration (`ESC` Menu)

| Physics & Environment (`Game Settings`) | Clogging, Controls & AI (`Game Settings`) |
|:---:|:---:|
| ![Simulation Settings](docs/images/settings_simulation.png) | ![Clogging and Controls Settings](docs/images/settings_clogging_controls.png) |
| *Engine power, speed governor, quality, moisture & wear* | *Clogging rules, sensor progression, AI tuning & trip reset* |

| HUD, Units & Hints (`General Settings`) | Audio (`General Settings`) |
|:---:|:---:|
| ![HUD & Visuals Settings](docs/images/settings_visuals.png) | ![Audio Settings](docs/images/settings_audio.png) |
| *HUD mode, layout variant, toggles, units & tutorials* | *In-cab alert buzzer mode & volume* |

#### ⚙️ Game Settings (21 Server & Host Controlled Options)
*Grouped into 4 thematic sections: **Physics & Speed**, **Environment & Field Factors**, **Clogging**, and **Controls, AI & Trip**.*

| Setting | Options | Description |
|:---|:---:|:---|
| **Engine Power Limit** | Arcade / Normal / Realistic | Scales engine working load demand while keeping authentic horsepower ratings |
| **Enable Speed Limiter** | Off / On | Enables dynamic cruise speed regulation |
| **Speed Governor Mode** | Adaptive (Look-Ahead) / By Machine Tier | Selects speed governor algorithm (default: **Adaptive (Look-Ahead)**) |
| **Unloading Auger Load** | Off / On | Simulates unloading auger/conveyor PTO load (~7–10% engine load) when discharging on the go |
| **Enable Crop Loss** | Off / On | Toggles physical grain loss deductions |
| **Crop Loss Penalty** | Arcade / Normal / Realistic | Scales overload, moisture, slope, and calibration crop losses (`Realistic` `1.35x` env / `2.0x` overload) |
| **Crop Quality & Grades** | Off / Analytics Only / Full (Pricing) | Tracks impurity, damage, tailings & Class 1–4 grades; `Full` applies elevator tariffs (`+5% / 0% / -8% / -16%`) |
| **Moisture Impact** | Off / On | Enables 3-layer moisture drag, separation penalties, probes & hopper tracking |
| **Moisture Source** | Built-in (RH) / External Sync | Uses RH's built-in microclimate engine or syncs from an external moisture provider |
| **Weed Resistance** | Off / On | Enables cutterbar and drum weed drag |
| **Weed Speed Protection** | Off / On | Gently lowers target engine load (up to -14%) in dense weeds |
| **Slope Losses** | Off / On | Enables 3D body gyroscope hillside cascade losses (`Roll`/`Pitch`) |
| **Mechanical Wear Losses** | Off / On | Enables cutterbar knife & rotor wear losses/drag |
| **Combine Clogging** | Off / Reverse Only / Realistic (Reverse + On-Foot) | Controls clogging mechanics and clearing requirements |
| **Clog Sensitivity** | Low (0.6x) / Standard (1.0x) / High (1.5x) | Scales how quickly feeder blockage accumulates |
| **Clogging Causes** | Overload Only / All (Load + Moisture & Weeds) | Selects which factors can induce clogging |
| **Clog Auto-Slowdown (>65%)** | Off / On | Automatically reduces speed above 65% clog strain to help prevent a 100% jam |
| **Sensor Progression** | Realistic Progression / Free Telemetry | Controls whether electronics tiers gate HUD telemetry (`--%` on Tier 1) or keep all HUD cells visible |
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

Realistic Harvesting includes an interactive **14-chapter handbook** under `ESC → In-Game Help → Realistic Harvesting` (including **Chapter 14: Grain Quality & Elevator Grading**), translated into all **27 FS25 languages (`832` keys per file)**:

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
- **Dynamic Two-Component Auto-Discovery:** For custom map crops, RH reads `FruitTypeDesc` / `FillTypeDesc` bulk density, `literPerSqm`, straw yield, and cut height directly from the map XML to calculate authentic threshing energy and **factory baseline calibration targets** automatically (`[FACTORY]` presets).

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
- Built-in **3-layer moisture simulation** (`Grain`, `Straw/Dew`, `Soil`) anchored to each crop's equilibrium limit (e.g. **`14.5%`** cereals, **`9.5%`** canola, **`22.0%`** maize) with elevation/slope/edge microclimate adjustments, or switchable to **`External Sync`**.
- **Two Custom 3D Handheld Probes** (hold **Left Mouse Button** to sample, **`Esc`** closes the popup without opening the pause menu, backlit 3D LCD readouts & custom 2D audio, available under `Store → Hand Tools`):
  - **`RH ProGrain M1` (€450):** Grain & standing-crop analyzer (`1.5 s` hold test; ignores harvested stubble and root crops). Reads **Moisture %, safe limit/range, ambient temperature, microclimate tag, harvest advice, plus Quality Class (`1–4`), Trash %, Cracked %, and Price Modifier** inside combine hoppers, loaded trailers, and farm silos — with full `External Sync` support.
  - **`RH TerraProbe S1` (€320):** Subsurface topsoil probe (`1.35 s` hold test) for root-crop fields and digging drag (`Dry / Optimal / Sticky / Muddy / Frozen`), root-crop quality (**`Dirt Tare %`, `Bruised %`, `Class 1–4`**) inside harvesters, trailers, and silos, plus surface wetness on straw, hay, or grass windrows and bales (filters out non-crop heaps).
- **Persistent Interactive Multi-Crop Silo Scanner:** Scanning a farm silo opens a persistent readout popup with a **`×`** close button showing exact stored volume for each compatible crop and clickable **`<` / `>`** arrow buttons (`< N / M >` switcher — also controllable via **`Left` / `Right`** arrow keys, **`A` / `D`**, or mouse wheel) to inspect every batch inside the silo.

| RH ProGrain M1 (Grain & Silos) | RH TerraProbe S1 (Soil & Windrows) | Hand Tools Storefront |
|:---:|:---:|:---:|
| ![RH ProGrain M1 Probe](docs/images/probe_prograin.png) | ![RH TerraProbe S1 Probe](docs/images/probe_terraprobe.png) | ![Hand Tools Shop](docs/images/probes_shop.png) |
- **Hopper & Trailer Tracking:** Both moisture and quality batches transfer from combine hoppers into trailers and silos, persist across savegames, and sync in multiplayer.
- **3-Zone `+4.0%` Balance:** Adapting threshing, concave, airflow, and sieve settings to wet conditions mitigates moisture losses and slows clogging buildup. Combine moisture sensors update strictly during active crop intake.

---

## 🔗 Part IV: Ecosystem, Mod Compatibility & Diagnostics

- **[Precision Farming (PF)](https://www.farming-simulator.com/mod.php?mod_id=318936):** Native yield scaling across soil/nitrogen zones + zero-gap magnetic HUD docking.
- **External Moisture Providers (`External Sync`):** Switch `Moisture Source = External Sync` to integrate compatible external grain or field moisture mods — keeping `SOIL` and `FORAGE` channels protected unless explicitly supported, and suppressing duplicate wet-grain grading penalties. Mod authors can integrate directly via [`RH_Api.registerMoistureProvider`](#-developer--modder-api-rh_api).
- **[Realistic Mechanical Systems](https://github.com/Squallqt/FS25_RealisticMechanicalSystems):** Integrates via `RH_Api.registerWearProvider` so engine condition, thresher wear loss, and dull cutterbars dynamically feed into RH power and yield calculations.
- **3D Cab Dashboard Bridge (`RH_DashboardBridge`):** Exposes live `rh.*` dashboard channels (`vehicle.rh.dashboards`) for custom 3D cab displays.
- **Modular Platforms (NEXAT) & Windrow Pickups:** Hierarchy-aware power resolution and zero-cutter-drag swath intake.
- **In-Game Live Diagnostics (`rhDiag`):** Open via game console (`~`) for real-time telemetry, gate status, governor trace, and focused single-harvester session recording (`modSettings/FS25_RealisticHarvesting/rh_diag_session.txt`).

---

### 🔌 Developer & Modder API (`RH_Api`)

Realistic Harvesting exposes a global read/integration table (`RH_Api`, with backward-compatible `RH_API`, `RHM_Api`, and `RHM_API` aliases) via `getfenv(0)`. Because FS25 loads mods alphabetically, always access it lazily inside mission lifecycle hooks (`loadMap` / `FSBaseMission.loadMapFinished`) and clean up mission-scoped providers in `deleteMap`.

#### Integrating a Custom External Moisture Provider

Third-party moisture mods can plug cleanly into Realistic Harvesting's **`ESC → Game Settings → Moisture Source`** switch via `RH_Api.registerMoistureProvider` — with **zero** changes needed inside RH itself.

##### 1. Source Selection, Priority & Automatic Refresh
- **`Built-in (RH)` (`moistureSource == 1`):** RH uses its own 3-layer moisture engine and shows a one-time in-game notification letting the player know an external moisture provider is detected and can be enabled via `External Sync`.
- **`External Sync` (`moistureSource == 2`):** RH routes queries to the **highest-priority** registered API provider. Multiple providers are sorted by numeric `priority` descending (default: `100`); ties break in favor of the most recently registered entry.
- Re-registering the same `id` replaces that entry in place. Calling `registerMoistureProvider` or `unregisterMoistureProvider` immediately refreshes active combine moisture telemetry.

##### 2. Mod Load Order, Lifecycle & Multiplayer Rules
- **Always look up `RH_Api` lazily** via `getfenv(0).RH_Api` (or `RHM_Api` legacy alias) inside `loadMap` / `FSBaseMission.loadMapFinished` — **never** at script top-level, because FS25 loads mods alphabetically.
- **Unregister on exit** inside `deleteMap` using `rhApi.unregisterMoistureProvider(id)` so mission reloads stay clean.
- **Register on BOTH server and client** (`addModEventListener` runs on both sides automatically):
  - **Server:** drives combine physics, engine load, crop loss, clogging, and hopper/trailer moisture tracking.
  - **Client:** drives handheld probes (`RH ProGrain M1` / `RH TerraProbe S1`), UI previews, and terminal readouts.

##### 3. Exact Callback Resolution Order & Call Sites
At least one of the 5 callbacks below is required; all others are optional. Returning `nil` from any callback falls back cleanly to RH's native value for that specific query.

- **Combine / Harvester sampling (`sampleVehicleMoistureInto`):**
  1. `getVehicleMoisture(vehicle, fillTypeIdx, ctx)`
  2. `getMoistureAtPosition(x, z, cropName, fillTypeIdx, ctx)` *(only when actively harvesting / `ctx.preferFieldPosition == true`)*
  3. `getObjectMoisture(vehicle, fillTypeIdx, nil)` *(stored hopper/tank fallback)*
  4. `getMoistureAtPosition(x, z, cropName, fillTypeIdx, ctx)` *(idle/non-working fallback)*
  5. Native RH 3-layer moisture value if all above return `nil`.
- **Handheld Probes (`RH ProGrain M1` / `RH TerraProbe S1`):**
  - Standing crops, soil, and windrows call `getMoistureAtPosition(x, z, cropName, fillTypeIdx, ctx)`.
  - Combines, trailers, wagons, bales, and farm silos call `getObjectMoisture(object, fillTypeIdx, fillUnitIndex)`.
  - **Important:** `fillUnitIndex` is a **numeric fill unit index** when querying a vehicle compartment, or **`nil`** when querying a bale, silo placeable, or generic object (including the combine fallback in step 3 above). Always guard `if fillUnitIndex ~= nil`.

##### 4. Channel Protection & `ctx.moistureMode` Filtering
`ctx` is passed as `{ x, z, preferFieldPosition, machineType, isPickup, vehicle, cropName, moistureMode }`:
- **NEVER store a reference to `ctx` across calls** — RH reuses a single internal table to keep hot loops zero-allocation. Copy out any field you need immediately.
- All 5 possible `ctx.moistureMode` values:
  - `"grain"` — cereals, oilseeds, pulses, maize, rice.
  - `"soil"` — subterranean root crops & topsoil (`protected` by default unless `supportsSoil = true`).
  - `"forage"` — direct-cut silage/forage crops (`protected` by default unless `supportsForage = true`).
  - `"surface"` — cotton, grapes, olives, spinach, green beans *(DOES invoke your provider)*.
  - `"windrow"` — hay, straw, or grass windrows/swaths (`ctx.isPickup == true`; *DOES invoke your provider*).
- **Best practice:** Because `"surface"` and `"windrow"` invoke your provider, explicitly filter `ctx.moistureMode` (and `cropName` / `fillTypeIdx`) and return `nil` for any channel or crop your mod does not simulate so RH keeps handling it natively.

##### 5. Units, Normalization, Clamping & Safe Thresholds
- **Automatic fraction-to-percent conversion:** Any finite numeric return value in `(0, 1]` is multiplied by `100` (e.g. `0.152` → `15.2%`). Returning `nil`, `<= 0.001`, `NaN`, or `±inf` falls back cleanly to RH.
- **Clamping ranges:**
  - Moisture readings (`getMoistureAtPosition`, `getVehicleMoisture`, `getObjectMoisture`): **`4.0` – `92.0%`**.
  - Upper threshold (`getCropMoistureLimit`): **`5.0` – `85.0%`**.
  - Lower dry floor (`getCropMoistureMinDry`): **`0.0` – `50.0%`** (`0` disables over-dry shatter loss; if `minDry >= limit - 1.5`, RH automatically lowers it to `max(0, limit - 2.5)` when `limit >= 6.5`, else `0`).
- **Critical threshold rule:** `getCropMoistureLimit` must return the **field-harvesting upper threshold** (e.g. `14.5` wheat, `9.5` canola, `22.0` maize) where threshing drag and clogging penalties begin — **NOT** a dry-storage / grain-dryer target setpoint.

##### 6. Quality Grading, `RH Map` & Error Handling
- **No double-penalization:** When `External Sync` is active with a registered API provider, RH automatically suppresses its own wet-grain moisture deduction in Class 1–4 elevator grading while still grading `Impurity` (Trash/Dirt/Leaves) and `Cracked/Bruised %`.
- **`RH Map` isolation:** The fullscreen `RH Map` remains strictly RH's internal terrain/field heatmap — it never invokes external provider callbacks per pixel, and displays an `"External moisture source active"` notice banner on the Surface layer when `External Sync` is active.
- **Fail-fast errors (no silent `pcall`):** Provider callbacks are called directly (matching `RH_Api.registerWearProvider` and `RH_Api.dispatch`). Invalid provider registrations are rejected with a warning, and any Lua error inside a provider surfaces directly in `log.txt` with your exact file and line number.

##### 7. Complete Production-Ready Example

```lua
local PROVIDER_ID = "my_moisture_mod"

-- Set of moistureMode channels your mod actually simulates.
-- Return nil for everything else so RH uses its own calibrated curves.
local SUPPORTED_MODES = {
    grain = true,
    -- surface = true,
    -- windrow = true,
}

local function resolveMyCropKey(cropName, fillTypeIdx)
    if type(cropName) == "string" and cropName ~= "" then
        return string.upper(cropName)
    end
    if fillTypeIdx ~= nil and g_fillTypeManager ~= nil then
        return g_fillTypeManager:getFillTypeNameByIndex(fillTypeIdx)
    end
    return nil
end

local myProvider = {
    id = PROVIDER_ID,           -- unique string ID (re-registering same ID replaces it)
    priority = 100,             -- optional, higher wins (default: 100)
    supportsSoil = false,       -- true only if your mod models subterranean soil/root moisture
    supportsForage = false,     -- true only if your mod models direct-cut forage moisture

    -- Optional: moisture (%) at world coordinates (x, z).
    -- Called for combines (field sampling) and handheld probes (standing crop / windrow).
    getMoistureAtPosition = function(x, z, cropName, fillTypeIdx, ctx)
        if ctx ~= nil and not SUPPORTED_MODES[ctx.moistureMode] then
            return nil -- let RH handle soil / forage / surface / windrow natively
        end
        local key = resolveMyCropKey(cropName, fillTypeIdx)
        if key == nil then
            return nil
        end
        -- Replace with your mod's spatial moisture lookup (return % or (0,1] fraction, or nil):
        return 15.2
    end,

    -- Optional: live moisture (%) for a combine/harvester (takes priority over position).
    getVehicleMoisture = function(vehicle, fillTypeIdx, ctx)
        if ctx ~= nil and not SUPPORTED_MODES[ctx.moistureMode] then
            return nil
        end
        -- Example: return your live sensor reading for this harvester, or nil to fall through
        return nil
    end,

    -- Optional: stored moisture (%) for a combine, trailer, bale, or silo placeable.
    -- fillUnitIndex is numeric for vehicle compartments, or nil for bales / silos / fallback queries.
    getObjectMoisture = function(object, fillTypeIdx, fillUnitIndex)
        if object == nil then
            return nil
        end
        if fillUnitIndex ~= nil then
            -- Vehicle fill unit (trailer / wagon / combine hopper compartment)
            -- e.g. return myMod:getVehicleUnitMoisture(object, fillUnitIndex)
            return nil
        end
        -- Bale, silo placeable, or generic combine fallback query
        -- e.g. return myMod:getStoredObjectMoisture(object, fillTypeIdx)
        return nil
    end,

    -- Optional: upper safe HARVESTING moisture limit (%) for a crop (clamped 5..85%).
    -- Return the field-harvesting threshold, NOT a dry-storage dryer setpoint.
    getCropMoistureLimit = function(cropName, fillTypeIdx, ctx)
        if ctx ~= nil and not SUPPORTED_MODES[ctx.moistureMode] then
            return nil
        end
        local key = resolveMyCropKey(cropName, fillTypeIdx)
        if key == "WHEAT" or key == "BARLEY" or key == "OAT" then
            return 14.5
        elseif key == "CANOLA" then
            return 9.5
        elseif key == "MAIZE" or key == "CORN" then
            return 22.0
        end
        return nil -- unknown crop -> RH built-in limit
    end,

    -- Optional: lower optimal moisture floor (%) before over-dry shatter losses apply (0..50%).
    -- Return 0 to disable over-dry losses for a crop, or nil to use RH's built-in floor.
    getCropMoistureMinDry = function(cropName, fillTypeIdx, ctx)
        if ctx ~= nil and not SUPPORTED_MODES[ctx.moistureMode] then
            return nil
        end
        local key = resolveMyCropKey(cropName, fillTypeIdx)
        if key == "WHEAT" or key == "BARLEY" or key == "OAT" then
            return 10.5
        elseif key == "CANOLA" then
            return 6.5
        end
        return nil
    end,
}

-- Register inside loadMap (safe regardless of alphabetical mod load order):
local myRhBridge = {}
function myRhBridge:loadMap(name)
    local rhApi = getfenv(0).RH_Api or getfenv(0).RHM_Api
    if rhApi ~= nil and rhApi.registerMoistureProvider ~= nil then
        local ok, regId = rhApi.registerMoistureProvider(PROVIDER_ID, myProvider)
        if ok and rhApi.getActiveMoistureSource ~= nil then
            local srcKind, srcId, isExt = rhApi.getActiveMoistureSource()
            Logging.info("[MyMod] RH moisture bridge registered (%s) | active=%s:%s ext=%s",
                tostring(regId), tostring(srcKind), tostring(srcId), tostring(isExt))
        end
    end
end

function myRhBridge:deleteMap()
    local rhApi = getfenv(0).RH_Api or getfenv(0).RHM_Api
    if rhApi ~= nil and rhApi.unregisterMoistureProvider ~= nil then
        rhApi.unregisterMoistureProvider(PROVIDER_ID)
    end
end
addModEventListener(myRhBridge)
```

##### 8. Quick Integration Verification Checklist
1. **Registration check:** Confirm `log.txt` prints `[OK] RH_MoistureAdapter: Registered API moisture provider '<id>' (priority=...)` on both server and client.
2. **Active source check:** Leave `Moisture Source = Built-in (RH)` → verify `RH_Api.getActiveMoistureSource()` returns `"rh", "rh", false` and the detection notice triggers once; switch to `External Sync` → verify it returns `"api", "<id>", true`.
3. **Combine & console check:** Harvest a supported grain crop and run `rhDiag` in the console (`~`) to confirm `ExternalSync` source, expected moisture %, and expected crop limit.
4. **Probe check:** Test `RH ProGrain M1` on standing grain, a combine hopper, a loaded trailer, and a farm silo (checking both numeric `fillUnitIndex` and `nil` silo paths).
5. **Channel protection check:** Verify root crops (soil), forage choppers, and unsupported crops fall back seamlessly to RH's native limits/readings.
6. **Reload / MP check:** Return to the main menu and load a savegame again — confirm `deleteMap` unregisters cleanly and `loadMap` re-registers without errors or duplicates, then repeat on a Dedicated Server / MP client.

#### Key `RH_Api` Reference

| Function | Description |
|:---|:---|
| `registerMoistureProvider(idOrProvider, provider)` | Register (or replace by ID) an external moisture provider for `External Sync` mode. Returns `ok, providerId`. |
| `unregisterMoistureProvider(idOrProvider)` | Remove a registered moisture provider by ID or table reference. Returns `removed`. |
| `getMoistureProvider()` | Returns `provider, providerId` for the highest-priority API provider, or `nil, nil`. |
| `getMoistureSource()` | Returns configured moisture source mode (`1` = `Built-in (RH)`, `2` = `External Sync`). |
| `getActiveMoistureSource()` | Returns `sourceKind` (`"rh"`, `"api"`, `"global"`, `"grain"`), `providerId`, and `isExternalActive`. |
| `getMoisture(vehicle)` / `getMoistureSnapshot(vehicle, fillType)` | Read active crop moisture (%) or full 3-layer moisture/microclimate snapshot. |
| `getEngineLoad(vehicle)` / `getPowerBreakdown(vehicle)` | Read live engine load (%) and 7-field HP distribution (`pTotal`, `effectiveHp`, `pBase`, `pHeader`, `pProcess`, `pChopper`, `pSoil`). |
| `getGrainGrade(vehicle)` | Returns current crop quality class (`grade`, `0` = N/A, `1–4`) and elevator price modifier (`priceMod`). |
| `getContainerQuality(vehicle, fillUnitIdx)` | Returns tracked batch quality table `{ fillType, moisture, impurity, cracked, grade, priceModifier, machineType }`, or `nil`. |
| `registerWearProvider(provider)` | Replace mechanical wear inputs (`getWearLoss`, `getEnginePowerHp`, `getPowerDemandFactor`). |
| `registerEventListener(eventName, callback)` | Subscribe to RH events (`"onOverload"`, `"onCropChanged"`, `"onSettingsChanged"`). |

---

## ❓ Frequently Asked Questions (FAQ)

**Q: Why are there no green boxes on the calibration sliders anymore?**  
RH now models real coupled 2-stage separation, cleaning, and tailings return physics with subtle factory **`Base`** reference ticks — use the live `SEP` / `CLN` / `TAILINGS` bars, **Bunker Quality** card (Tier 2+), and directional **`▲`/`▼` Advisor** (Tier 3+) inside the unified 4-tab OEM Terminal instead of chasing static green zones.

**Q: How does Grain Quality & Elevator Grading affect my harvest?**  
Combines track impurity (Trash/Dirt/Leaves), damage (Cracked/Bruised), and moisture across your bunker, trailers, silos, and trains. In `Full (Pricing)` mode, owned deliveries receive elevator tariffs from **`+5%` (Class 1)** to **`-16%` (Class 4)**, while contracts remain protected. Switch to `Analytics Only` or `Off` in `ESC → Game Settings → Crop Quality & Grades`.

**Q: How do I inspect multiple crops inside a farm silo?**  
Equip **`RH ProGrain M1`** (or **`RH TerraProbe S1`** for root/forage materials), aim at the silo, and hold **Left Mouse Button**. A persistent popup opens (with **`×`** close button and **`Esc`** support) showing stored volume per crop — cycle crops using **`Left`/`Right` arrow keys**, **`A`/`D`**, or the **mouse wheel**.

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
Yes. Set **Moisture Source** in `ESC → Game Settings → Realistic Harvesting` to **`External Sync`** to pull grain moisture from an external provider while keeping RH's built-in `SOIL` and `FORAGE` moisture limits intact. Otherwise leave it on **`Built-in (RH)`**.

**Q: Where can I find the in-game manual?**  
Open `ESC → In-Game Help → Realistic Harvesting` (**14 chapters**, available in all **27 languages**).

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
