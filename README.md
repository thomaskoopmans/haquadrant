# HAQuadrant

LMS server plugin + SqueezePlay applet for the Squeezebox Touch (fab4, 480x272). It rotates configurable screens with live Home Assistant values, in large high-contrast layouts designed for reading at two meters.

Version 1.2.13 provides four screen types:

| Type | Layout | Cells |
| --- | --- | --- |
| `quadrants` | 2x2 value cards with optional green/orange/red thresholds; the default for existing configurations | max 4 |
| `clock` | 24-hour clock; the background follows the relative price (0 = expensive/red, 100 = cheap/green); up to 2 sensor fields below the digits with the same threshold and color logic as quadrant cells | max 2 |
| `wattson` | One large power value, a five-segment gauge and a blue-to-red scale | 1 |
| `energy` | Dashboard: Touch clock, temperature, two large primary values and a balance line | 4, fixed order |

## Configuration

Paste the screen text into **LMS → Settings → Plugins → HAQuadrant Screensaver → Screen configuration**. One block per screen; separate screens with `---`. Lines starting with `#` are comments. A block without a type line is `quadrants`, so existing configurations keep working.

### Cell syntax

```text
entity | label | unit | decimals | low | high | color
```

Only `entity` is required; every other field is optional and may be left empty.

| Field | Meaning |
| --- | --- |
| `entity` | Home Assistant entity ID, or a virtual cell (see below) |
| `label` | Short text above the value |
| `unit` | Text below the value; empty uses the HA `unit_of_measurement` attribute |
| `decimals` | Digits after the decimal point; default 1 |
| `low`, `high` | Optional thresholds; one or both — a single trailing number sets `low` |
| `color` | Optional explicit color for this cell |

### Cell examples

Alternative forms of one cell line (pick one per cell, do not paste them all into one screen). Comments must be on their own line; a `#` after a cell line is parsed as field text:

```text
# minimal
sensor.outdoor_temperature | Buiten | C | 1
# low + high thresholds
sensor.home_power | Verbruik | W | 0 | 300 | 3000
# high threshold only (empty low field)
sensor.home_power | Verbruik | W | 0 | | 3000
# color in any trailing field
sensor.energy_cost | Kosten | EUR | 2 | green
# keyword form
sensor.energy_cost | Kosten | EUR | 2 | color | red
# color after thresholds
sensor.energy_cost | Kosten | EUR | 2 | 100 | 200 | blue
# empty unit = HA unit
sensor.price_now | Prijs | | 4
# ISO datetime state → countdown to that moment
sensor.meterkast_energy_price_forecast_eu_nl_combined_window_end | Tot goedkoop | | 0
```

A cell whose sensor state is an ISO 8601 datetime — Home Assistant sensors with device class `timestamp`, such as `..._combined_window_end` or `..._combined_window_start` — shows a countdown to that moment instead of the raw timestamp: `2d 5h 30 min` (NL: `2d 5u 30 min`) when more than a day remains, `5h 30 min` when more than an hour remains, and `45 min` under an hour. Days and hours appear only when they apply; minutes always show, and a past moment clamps to `0 min`. A `timestamp` sensor with a malformed state shows the documented `--` fallback. Leave the unit field empty — the countdown text carries its own units. The countdown refreshes with the 60-second value refresh.

Valid colors (case-insensitive input; the canonical token name is used): semantic colors `green`, `orange`, `red`, `blue`, `cyan`, `purple`, `magenta`, `electric`, `gas`, `accent`; layout tokens `value`, `label`, `stale`, `bg`, `panel`, `panelAlt`, `border`, `divider`, `clockText`, `energyLabel`, `energyPanel`, `energyPanelAlt`, `energyBorder`, `gaugeOff`. Unknown names are ignored, so existing lines parse exactly as before. An explicit color wins over threshold colors and over the shared price background for that cell.

### Screen examples

````text
# quadrants — up to 4 cells; thresholds color the value and accent
quadrants
sensor.grid_power | Net | W | 0 | 500 | 1500
sensor.solar_power | Zon | W | 0
virtual.price_advice | Stroom | | 0
virtual.current_cost | Kosten nu | | 2
---
# clock — up to 2 normal sensor fields below the digits (no virtual cells)
clock
sensor.electricity_meter_power_consumption | Huidig verbruik | W | 0
sensor.electricity_meter_power_production | Zonneopbrengst | W | 0
---
# wattson — 1 power cell; low/high set the gauge scale (default 300/3000)
wattson
sensor.home_power | Verbruik | W | 0 | 300 | 3000
---
# energy — 4 cells in fixed order: left primary, right primary, balance, temperature
energy
sensor.electricity_cost_today | Stroom | EUR | 2
sensor.gas_cost_today | Gas | EUR | 2
sensor.meter_balance | Saldo | EUR | 2
sensor.outdoor_temperature | Buiten | C | 1
````

Cells beyond the maximum are ignored. Missing, unknown, unavailable or malformed sensor values show `--`.

Screen notes:

- **quadrants**: low-is-cheap green/orange/red text and accents; thresholds also supply fallback backgrounds when no relative price score is available.
- **clock**: with fields present the digits render in a capped top band (about 119 pt) and the values around 45 pt; a clock without fields keeps the legacy full-body rendering unchanged. Field values use the same color logic as quadrant cells: low/high thresholds tint the value green/orange/red, an explicit color override wins, and datetime states show a countdown.
- **wattson**: default thresholds 300/3000 in the sensor's own unit (use W thresholds for a W sensor). The value starts at 144 pt and shrinks no further than 64 pt; the five bands run blue, cyan, purple, magenta, red. The color sequence is an approximation — the original REUK page blocked automated access — not a verified copy of the original device.
- **energy**: cells are positional — left primary, right primary, balance, temperature in the top-right corner; the top-left clock comes from the Touch. The primary tiles are not hard-coded to a domain, so solar helpers are valid. The applet reads current states through the Home Assistant REST API; it does not read Energy frontend cards or WebSocket data. For euro values, use daily cost and balance helpers.

### Virtual cells (quadrants only)

| Cell | Shows |
| --- | --- |
| `virtual.price_advice` | `Goedkoop`/`Duur` (Cheap/Expensive) with countdown and window boundary, derived from the forecast entity |
| `virtual.current_cost` | Power × current retail price → EUR/uur, e.g. `2000 W × 0,25 EUR/kWh = 0,50 EUR/uur` |
| `virtual.cheap_countdown` | Legacy numeric countdown from the forecast's `raw_today`/`raw_tomorrow` series |

`virtual.price_advice` prefers a complete retail window, falls back to the market window and finally to the raw series. `virtual.current_cost` requires a W/kW power state and an EUR/kWh price; invalid input shows `--`. A positive cost in the red price band appends the warning "Expensive at this rate" / "Duur als je zo doorgaat". Clock, Wattson and Energy reject virtual cells.

New installations receive the default from `examples/forecast.conf` (mirrored byte-for-byte in `Plugin.pm`); existing installations keep their saved configuration. `examples/forecast-all.conf` is an optional technical reference with 18 screens, not the default.

## Plugin settings

LMS → Settings → Plugins → HAQuadrant Screensaver:

| Setting | Default | Notes |
| --- | --- | --- |
| Custom HA URL | empty | Only needed when LMS runs outside Home Assistant OS |
| Custom long-lived token | empty | Same; never commit a real token |
| Seconds per screen | `10` | Rotation per screen, clamped to 3–300 |
| Forecast entity | `sensor.meterkast_energy_price_forecast_eu_nl_price_forecast_series` | Feeds the virtual cells and the derived retail price |
| Power consumption sensor | `sensor.electricity_meter_power_consumption` | Feeds `virtual.current_cost` |
| Relative cheapness sensor | empty | Optional override for the derived `combined_score_now` score (0–100) |
| Legacy: red at or below | `30` | Band threshold for older applets (0–100) |
| Legacy: green at or above | `70` | Same |
| Screen configuration | `examples/forecast.conf` | The screen text described above |

When LMS runs as a Home Assistant OS add-on, leave URL and token empty: the plugin reads `SUPERVISOR_TOKEN` automatically and the settings page shows `Active mode: supervisor`.

The relative price score (0–100) colors every quadrant card and the clock background: 0 = red/expensive, 50 = orange, 100 = green/cheap. Leave the override empty to use the derived `combined_score_now` sensor automatically; missing or invalid data keeps the documented fallback.

## Install on LMS and Touch

The preferred route is the official Lyrion extension repository:

1. Add `https://github.com/thomaskoopmans/haquadrant/releases/latest/download/repo.xml` once under LMS `Settings > Manage Plugins > Additional Repositories` and click Apply.
2. Install the HAQuadrant server plugin from `Manage Plugins`; restart LMS if prompted.
3. Open `Settings > Plugins > HAQuadrant Screensaver`, configure the HA connection, rotation and screens, then save.
4. On the Touch: `Settings > Advanced > Applet Installer`, select HA Quadrant and install; restart if prompted.
5. Select HA Quadrant under `Settings > Screensaver`.

Values refresh every 60 seconds, clocks update every second, and tap exits the screensaver. A version bump never requires changing the repository address: the stable URL serves the newest `repo.xml`, which links immutable versioned ZIPs.

Legacy manual fallback for existing setups only: copy `server-plugin/HAQuadrant` including `AppletDist` into the LMS `Plugins` directory and use `http://<lms-ip>:9000/plugins/HAQuadrant/repo.xml` in Applet Installer.

## Build and local checks

Run from the repository root:

```bash
prove -Iserver-plugin t/
lua tests/test_util.lua
python3 -m py_compile scripts/render_repository.py tests/test_repository.py tests/touch/preflight.py
python3 tests/test_repository.py
bash scripts/build.sh
```

Prerequisites: LMS 8.0+, a SqueezePlay player, Home Assistant, Perl with `Test::More`, a Lua 5.1-era interpreter, Python 3 (standard library only) and `zip`/`unzip`/`shasum`.

For a publishable build, set the versioned artifact base URL whose tag matches the plugin version:

```bash
HAQUADRANT_REPO_BASE_URL="https://github.com/thomaskoopmans/haquadrant/releases/download/1.2.13" bash scripts/build.sh
```

The build writes `dist/`: the flat four-file applet zip (also copied to `server-plugin/HAQuadrant/AppletDist/HAQuadrant.zip`), versioned plugin and applet zips, and `repo.xml` with both SHA-1 values. Without `HAQUADRANT_REPO_BASE_URL` the XML uses the reserved `example.invalid` placeholder and is not publishable. The applet zip must stay flat — directory entries can hang the SqueezePlay installer — and the build checks this. The build only writes local files; publishing requires explicit authorization.

## Repository layout

```text
AGENTS.md                         Instructions for coding agents
docs/plugin-best-practices.md     Lyrion guidance and project review
docs/release-notes.md             Per-version verification history
server-plugin/HAQuadrant/         LMS plugin, settings and metadata
radio-applet/HAQuadrant/          SqueezePlay Lua applet and pure helpers
scripts/build.sh                  Builds legacy and official Lyrion artifacts
scripts/render_repository.py      Validates packages and renders repository XML
t/                                Perl tests: parsing, colors, plugin load
tests/test_util.lua               Lua tests for pure layout and color helpers
tests/test_repository.py          Repository package and XML tests
tests/applet_harness/             Lua applet harness with framework mocks
tests/ha/test_helpers.yaml        Isolated Home Assistant test helpers
tests/touch/preflight.py          LMS/Touch JSON-RPC preflight
examples/screens.conf             Five-screen isolated test configuration
examples/forecast.conf            Actionable default, mirrored in Plugin.pm
examples/forecast-all.conf        Full technical reference (18 screens)
```

`dist/` and `server-plugin/HAQuadrant/AppletDist/HAQuadrant.zip` are generated build outputs; never edit them directly.

## Design notes

One UI source of truth: the Lua applet in `radio-applet/HAQuadrant/`. SqueezePlay is the authoritative preview — make visual changes there, not in a parallel web UI. Dimensions follow the Fibonacci sequence `1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144`. Large fonts, high contrast and the 24 px footer are accessibility requirements for two-meter reading; reducing them requires a physical Touch check. `HAQuadrantUtil.lua` stays free of Jive imports so its helpers test with plain Lua 5.1. See `docs/plugin-best-practices.md` for the primary Lyrion references and remaining real-device verification.

## Touch preflight and acceptance

`examples/screens.conf` defines five isolated test screens. Create the four Number helpers from `tests/ha/test_helpers.yaml` first (but not `input_number.haquadrant_test_missing`), set the rotation to 5 seconds, then run:

```bash
export LMS_URL="http://<lms-ip>:9000"
export TOUCH_MAC="<touch-mac>"   # optional, with multiple players connected
python3 tests/touch/preflight.py
```

To validate the hosted repository instead of the on-LMS endpoint:

```bash
export HAQUADRANT_REPO_URL="https://github.com/thomaskoopmans/haquadrant/releases/latest/download/repo.xml"
export HAQUADRANT_REQUIRE_PLUGIN=1
python3 tests/touch/preflight.py
```

This checks package downloads and SHA-1 values; it does not add the repository to LMS or install software. It does not replace visual acceptance on the physical Touch: check the Wattson color boundaries, Energy layout, rotation, tap behavior, restart recovery and two-meter readability.

## Release history

Full verification evidence per version lives in `docs/release-notes.md`.

| Version | Change |
| --- | --- |
| 1.2.4 | Fix screensaver-activation crash (nonexistent `getCurrentPlayer` method) |
| 1.2.5 | Server resolution aligned with the Nornode reference (`getSlimServer()` inside pcall) |
| 1.2.6 | LMS settings Save button (missing `settings/footer.html` include) |
| 1.2.7 | Boot-time screensaver registration hardening |
| 1.2.8 | Fix out-of-memory crash: measure-once text fitting + contained framework entry points |
| 1.2.9 | Clock rebalance: smaller digits, sensor values around 45 pt |
| 1.2.10 | Per-cell color override in the screen configuration |
| 1.2.11 | Datetime sensors (device class `timestamp`) render as localized countdowns; EN/NL copy fixes and README overhaul |
| 1.2.12 | Fix mixed-case color names being ignored; settings copy fixes; color-name consistency test |
| 1.2.13 | Clock fields use the same threshold and color logic as quadrant cells |

## References

- [Home Assistant Energy documentation](https://www.home-assistant.io/docs/energy/)
- [Home Assistant grid sensor instructions](https://www.home-assistant.io/docs/energy/electricity-grid/)
- [Home Assistant REST API](https://developers.home-assistant.io/docs/api/rest/)
- [Lyrion JSON-RPC documentation](https://lyrion.org/reference/cli/using-the-cli/)
- [Lyrion repository file reference](https://lyrion.org/reference/repository-dev/)
- [GitHub: linking to the latest release asset](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases), used for the stable repository URL
- [HAQuadrant plugin best-practices review](docs/plugin-best-practices.md), with primary Lyrion development, packaging and localization references
- [Lyrion applet installer instructions](https://lyrion.org/reference/installing-applets/)
- [SqueezePlay applet documentation](https://wiki.lyrion.org/index.php/SqueezePlay_Applets.html), legacy read-only reference
- [Nornode lms-ha-screensaver](https://github.com/Nornode/lms-ha-screensaver), MIT-licensed reference for dispatch, async fetch, Supervisor auth and installer patterns
- [REUK Wattson description](http://www.reuk.co.uk/wordpress/shopping/wattson-energy-meter/) and [CNET Wattson review](https://www.cnet.com/culture/hands-on-with-the-wattson-wireless-power-monitor/), with the access limitation described above
