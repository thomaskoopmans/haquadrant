# HAQuadrant

HAQuadrant is an LMS server plugin plus a SqueezePlay applet for the Squeezebox Touch (fab4, 480x272). It rotates configurable screens and reads live values from Home Assistant.

Version 1.2.10 provides four screen types:

1. `quadrants`: four values with optional green, orange and red thresholds. This remains the default for existing configurations.
2. `clock`: a 24-hour clock without seconds and with a continuous 0–100 relative-cheapness gradient background. Up to two optional sensor fields appear below the clock; the actionable default shows current consumption and solar production in W. With fields present the digits render in a Fibonacci-capped top band (a step smaller than the legacy full-body clock) and the values render around 45 pt in a display-height row; without fields the legacy full-body clock is unchanged.
3. `wattson`: one large power value, a five-segment gauge and a blue-to-red color scale.
4. `energy`: a photo-inspired dashboard with local time, temperature, two large primary values and a balance line.

Wattson and Energy use large, high-contrast text for reading at approximately 2 meters.

## One UI source of truth

The publishable UI has one implementation: `radio-applet/HAQuadrant/` in Lua. SqueezePlay is the authoritative preview for the Squeezebox appearance. The external local lab's HTML/CSS/JS only transports native captures and provides test controls; it is not a second renderer or design system. Make visual changes in the Lua applet and verify them in SqueezePlay, not in a parallel web UI.

### Visual design and fitting

The current UI working tree uses black defaults with neutral borders and restrained semantic gradients. Quadrant cards and clock/Wattson backgrounds fade from black to their semantic color; accents and the active gauge use brighter gradients. A valid 0–100 relative-cheapness score gives every quadrant card and the clock a continuous red → orange → green color: 0 is expensive, 50 is midway and 100 is cheap. Text stays neutral or semantic and high-contrast; gradients are never painted over text. Its explicit Fibonacci sequence is `1, 2, 3, 5, 8, 13, 21, 34, 55, 89, 144`. The sequence drives the starting type sizes, card insets, accent widths, clock rules and Wattson gauge spacing. For example, cards use a 3 px inset and 2 px accent, while the Wattson gauge uses 13 px outer margins, 8 px gaps and 21 px-high segments.

This is an additive visual layer, not a license to make accessible text smaller. The established quadrant, Wattson and Energy text rectangles and minimum font sizes remain unchanged. The fitting helper tries an odd Fibonacci start once and then rejoins the legacy even-size ladder, so every previous fitting candidate remains available. The 24 px minimal footer is also retained. `tests/test_util.lua` checks the tokens, additive geometry, legacy layout contracts and the complete fitting ladders; physical two-meter readability still requires a Touch check.

## Repository layout

```text
AGENTS.md                         Instructions for coding agents
HANDOFF.md                        Current state and next actions
docs/plugin-best-practices.md      Primary Lyrion guidance and project review
server-plugin/HAQuadrant/         LMS plugin, settings and metadata
radio-applet/HAQuadrant/          SqueezePlay Lua applet and pure helpers
scripts/build.sh                  Builds legacy and official Lyrion artifacts
scripts/render_repository.py      Validates packages and renders repository XML
t/01-util.t                       Perl tests for parsing, colors and countdown logic
t/02-plugin-load.t                Plugin load and import regression tests
tests/test_util.lua               Lua tests for pure layout and color helpers
tests/test_repository.py          Repository package and XML tests
tests/ha/test_helpers.yaml        Isolated Home Assistant test helpers
tests/touch/preflight.py          LMS/Touch JSON-RPC preflight
examples/screens.conf             Five-screen isolated test configuration
examples/forecast.conf            Actionable default, mirrored in Plugin.pm
examples/forecast-all.conf        Optional full technical reference (18 screens)
```

`server-plugin/HAQuadrant/AppletDist/HAQuadrant.zip` and `dist/` are generated build outputs. This includes the legacy applet zip, versioned plugin and applet packages, SHA-1 files and `dist/repo.xml`. Do not edit them directly.

## Prerequisites

- LMS 8.0 or newer for the server plugin.
- A Squeezebox Touch or another compatible SqueezePlay player for the applet.
- Home Assistant for live sensor states.
- Perl with `Test::More` and `Time::Local` for the Perl tests.
- A Lua interpreter compatible with the applet's Lua 5.1-era syntax for the pure helper tests.
- Python 3 for the repository renderer, repository tests and preflight script. They use only the standard library.
- `zip`, `unzip` and `shasum` or `sha1sum` for the build.

## Build and local checks

Run from the repository root:

```bash
prove -Iserver-plugin t/
lua tests/test_util.lua
python3 -m py_compile scripts/render_repository.py tests/test_repository.py tests/touch/preflight.py
python3 tests/test_repository.py
bash scripts/build.sh
```

The repository tests also check that applet localization tokens have English and Dutch definitions in `strings.txt`, and that the publishable applet contains no parallel HTML/CSS/JS renderer. See `docs/plugin-best-practices.md` for the primary Lyrion references, the practices already implemented and the remaining real-device acceptance limits.

The build creates:

- `dist/HAQuadrant.zip`: the legacy flat applet zip, also copied to `server-plugin/HAQuadrant/AppletDist/HAQuadrant.zip`.
- `dist/HAQuadrant-Plugin-<version>.zip`: the server plugin with `Plugin.pm` and `install.xml` at archive root, including `AppletDist` for the legacy endpoint.
- `dist/HAQuadrant-Applet-<version>.zip`: a byte-identical, versioned copy of the flat applet zip for the hosted repository.
- `dist/repo.xml`: official Lyrion XML with both plugin and applet entries, download URLs and SHA-1 values.

The applet zip must remain flat: all four files at archive root and no directory entries. `scripts/build.sh` and the renderer check this because directory entries can hang the SqueezePlay applet installer.

Without configuration, `dist/repo.xml` uses the reserved `https://example.invalid/haquadrant` placeholder and is deliberately not publishable. For the selected GitHub Releases route, use a tag that matches the plugin version for the **artifact** base URL:

```bash
HAQUADRANT_REPO_BASE_URL="https://github.com/thomaskoopmans/haquadrant/releases/download/1.2.10" bash scripts/build.sh
```

For this GitHub base URL the build also prints the stable LMS repository URL:

```text
https://github.com/thomaskoopmans/haquadrant/releases/latest/download/repo.xml
```

Use that `releases/latest/download/repo.xml` address in LMS, not the versioned artifact base URL. Every release must include `repo.xml` and both versioned ZIPs. GitHub redirects the stable address to the newest release's XML, while the XML keeps immutable, versioned ZIP URLs. Therefore a version bump does not require a new LMS repository entry. Keep the version in the ZIP filenames: the Lyrion repository guide warns that unversioned archive names can reuse cached downloads and break upgrades.

Upload `repo.xml` and both versioned zips as assets on that release. The GitHub repository must be public because LMS downloads without GitHub credentials. The verified creator is `thomaskoopmans`. The build only writes local files; it does not publish artifacts, add a repository to LMS or install software.

## Configuration

Put each screen type on its own line and separate screens with `---`. Existing configurations without a type remain `quadrants`.

```text
clock
sensor.electricity_meter_power_consumption | Huidig verbruik | W | 0
sensor.electricity_meter_power_production | Huidige zonneopbrengst | W | 0
---
quadrants
sensor.current_percentage_in_electricity_price_range | Price now | % | 0
virtual.cheap_countdown | Cheap power | min | 0
---
wattson
sensor.home_power | Verbruik | W | 0 | 300 | 3000
---
energy
sensor.electricity_cost_today | Stroom | EUR | 2
sensor.gas_cost_today | Gas | EUR | 2
sensor.meter_balance | Saldo | EUR | 2
sensor.outdoor_temperature | Buiten | C | 1
```

The entity IDs are examples. Replace them with entities from your own Home Assistant installation.

Each cell uses this pipe-separated format:

```text
entity | label | unit | decimals | low | high | color
```

- `entity`: a Home Assistant entity ID, `virtual.cheap_countdown` (legacy numeric countdown), `virtual.price_advice` on `quadrants` only (localized cheap/expensive advice with countdown and window boundary), or `virtual.current_cost` on `quadrants` only (current usage multiplied by the current retail price). Clock fields accept normal sensor entities only; structured virtual cells are rejected there.
- `label`: short text above the value.
- `unit`: text below the value. If empty, the sensor unit is used.
- `decimals`: digits after the decimal point; the default is 1.
- `low` and `high`: optional thresholds. Quadrants use low-is-cheap green/orange/red text and accent colors, plus fallback backgrounds when no relative score is available. Wattson uses them for its blue-to-red scale. Energy ignores them for its fixed accent colors.
- `color`: optional explicit color override for that cell. Write a color name in any trailing field — for example `sensor.meterkast_electricity_meter_current_energy_cost | Huidige kosten | EUR | 2 | green` — or use the keyword form `... | 2 | color | green`, or append it after the thresholds `... | 2 | 100 | 200 | blue`. Valid names: `green`, `orange`, `red`, `blue`, `cyan`, `purple`, `magenta`, `value`, `label`, `stale`, `accent`, `electric`, `gas` and the other applet color tokens. The explicit color wins over derived threshold colors and over the shared relative-price background for that cell, in both clock and quadrant cells; unknown names are ignored and existing lines parse exactly as before.
- Quadrants and Energy accept at most four cells. Wattson accepts up to one power cell. Clock accepts up to two normal sensor cells, drawn side by side in the lower margin below the digit band, with a display-height (55 px) value row so values render around 45 pt. Extra cells are ignored. Below 224 px of body height or on a narrow surface, the clock retains its legacy full-body rendering without additive fields; a clock without cells is unchanged.

### Actionable price forecast

The plugin adds `virtual.price_advice` without changing the four screen types or the legacy `virtual.cheap_countdown`. Its default `forecast_entity` is `sensor.meterkast_energy_price_forecast_eu_nl_price_forecast_series`. The plugin derives the related cheapest-window entities from that name, prefers a complete retail window (the price on the actual bill), falls back to the market window, and finally falls back to the existing `raw_today`/`raw_tomorrow` series calculation. A complete retail window remains preferred even when the market window is active.

The cell shows `Goedkoop` with `nog … min · tot …` while the cheapest window is active, and `Duur` with `over … min · vanaf …` while waiting for the next one. Direct windows and the legacy series fallback both supply their known boundary. Times are formatted on the Touch's local clock; a different day includes `DD-MM`. `Duur` is an action label for **wait for the cheapest window**, not a claim that the current slot is the most expensive slot of the day. Missing, stale or malformed values produce `--` rather than invented advice. A single-point or flat legacy series has no measurable cheap window and produces the same fallback.

### Current usage cost

`virtual.current_cost` is a quadrants-only calculated cell. It reads the configured `power_entity` (default `sensor.electricity_meter_power_consumption`) and the current retail price derived from `forecast_entity` (`sensor.<prefix>_current_retail_price`). The formula is:

```text
cost in EUR/hour = power in W × retail price in EUR/kWh ÷ 1000
```

For example, `2000 W × 0,25 EUR/kWh` displays `0,50 EUR/uur`. Numeric cell values use the Dutch decimal comma; Home Assistant input and the numeric `raw` value used for calculations remain unchanged. `kW` is normalized to W. The power and price states must explicitly report `W` or `kW` and `EUR/kWh` respectively; missing, unknown, unavailable, malformed, negative-consumption or wrong-unit inputs show `--` rather than an invented amount. Negative retail prices remain valid credits. The cell accepts the normal decimals and threshold fields, and its default unit is `EUR/uur`.

When a valid **positive** cost coincides with a derived relative-price score in the configured red band (`clock_red_max`/`clock_green_min`, defaults 30/70), the plugin appends the localized warning `Duur zo doorgaan` to the cost unit and marks `cost_warning`. The current applet renders that warning in red bold text without changing the established text rectangles or minimum font sizes; older applets still receive the readable text in the unit. There is no warning for a missing or invalid score, an orange/green score, zero or negative cost, or an explicit clock-color override by itself. This is a relative-price warning, not a prediction of the final bill.

The plugin also derives `sensor.<prefix>_combined_score_now` from the forecast entity; with the default prefix this is `sensor.meterkast_energy_price_forecast_eu_nl_combined_score_now`. It returns that value as numeric `price_level` only when it is within 0–100. Current applets use it for every quadrant card background and the clock, interpolating continuously from red at 0 through orange at 50 to green at 100. The numeric score takes precedence over cheap/expensive advice, while each cell keeps its own text and accent color. A configured `clock_background_entity` is an explicit override for the derived score. Older applets receive `clock_background` as red/orange/green bands using the existing 30/70 thresholds. Missing or invalid derived scores retain the previous advice/countdown fallback; an invalid explicit override stays black. Values outside 0–100 are rejected rather than clamped. Without a shared score or advice color, cells use their own threshold backgrounds and missing values remain `--`.

New installations receive a clock with two fields below it—`Huidig verbruik` and `Huidige zonneopbrengst`, both in W—and one actionable price screen with four cells: price advice with countdown and window boundary, current retail price, current usage in W and current usage cost. With fields present the digits render in a Fibonacci-capped top band (`space.mega`, 144 px) instead of the full body, so the clock steps down from 144 pt while the values render around 45 pt in their display-height row; the 144-point starting font and 48-point minimum are unchanged, and a clock without fields keeps the legacy full-body rendering. The clock usage cell, quadrant usage cell and cost calculation share one power-entity fetch; solar production is fetched once for the second clock field. Phase, voltage and diagnostic measurements are not in the default. `Plugin.pm` embeds the same configuration as `examples/forecast.conf`; a repository test keeps those two copies byte-for-byte identical. Existing installations keep their saved `screens_config`; changing the default does not overwrite their LMS preferences. To replace the old tariff cell manually, use `sensor.electricity_meter_power_consumption | Huidig gebruik | W | 0` and set `power_entity` to the same sensor for the cost calculation. If the cost cell is not yet present, add `virtual.current_cost | Kosten nu | | 2`. To add the clock fields manually, put these two lines directly below `clock`: `sensor.electricity_meter_power_consumption | Huidig verbruik | W | 0` and `sensor.electricity_meter_power_production | Huidige zonneopbrengst | W | 0`.

`examples/forecast-all.conf` is an optional technical reference, not the default. It contains all 59 supplied entities across 18 screens for users who explicitly want that detailed rotation.

Empty units deliberately use the Home Assistant `unit_of_measurement` attribute. Missing or unavailable entities still show `--`; the examples do not invent sensor values. The technical entities are context, not inputs to an invented price model; the integration's cheapest-window result drives the advice and its combined score drives the relative color. The current-cost cell is only the explicit power-times-retail-price conversion documented above.

### Wattson

Wattson defaults to thresholds 300 and 3000 in the power sensor's unit. Use W thresholds for a W sensor or kW thresholds for a kW sensor.

| Value | Color | Band |
| --- | --- | --- |
| At or below low | blue | 0 |
| Lower intermediate range | cyan | 1 |
| Middle range | purple | 2 |
| Upper intermediate range | magenta | 3 |
| At or above high | red | 4 |

The renderer starts the value at 144 point and shrinks no further than 64 point. The large digits stay neutral and high-contrast; the semantic color is carried by gradients in the background, accent and active gauge segment rather than by recoloring the digits. Its five additive gauge segments are 21 pixels high, with 13 pixel outer margins and 8 pixel gaps. The legacy `wattsonSegmentRect` helper remains available at its original 22 pixel geometry for compatibility and regression coverage. This is one numeric-plus-color mode, not a reproduction of the original device's separate numbers-only, colors-only and low-power submodes.

The requested REUK page blocked automated access during authoring. The color sequence is therefore an approximation based on available search results and the CNET review, not a verified copy of the original device.

### Energy

Energy uses four positional cells:

1. Left primary tile, normally electricity today.
2. Right primary tile, normally gas today.
3. Balance line.
4. Temperature in the top-right corner. The top-left clock comes from the Touch.

The primary tiles are not hard-coded to a domain, so a solar-production helper can be used in either position. Primary values start at 89 point and shrink no further than 36 point; their labels and units retain the established minimums of 16 point.

For photo-like euro values, use daily cost and balance helpers. The applet reads current states through the Home Assistant REST API. It does not scrape calculated frontend cards and does not read the Energy dashboard's WebSocket data.

## Home Assistant authentication

When LMS runs as a Home Assistant OS add-on, leave HA URL and token empty. The plugin reads `SUPERVISOR_TOKEN` and calls `http://supervisor/core/api/states/...` automatically. The settings page should show `Active mode: supervisor`.

A custom HA URL and long-lived token are only needed when LMS runs outside Home Assistant or when a custom URL is explicitly configured. Never commit a real token.

The virtual `virtual.cheap_countdown` cell reads `raw_today` and `raw_tomorrow` from the configured forecast entity and calculates the next cheap-power transition inside the LMS plugin.

## Install on LMS and Touch

The preferred route is the official Lyrion extension repository. The build script only creates local artifacts; it does not publish them or change LMS.

1. Set `HAQUADRANT_REPO_BASE_URL` to the versioned GitHub Release **artifact** URL whose tag matches the plugin version, then run `bash scripts/build.sh`. This variable is for the ZIP links inside the XML, not for the LMS repository setting.
2. After explicit authorization and owner verification, create the matching tag and GitHub Release. Upload `dist/repo.xml`, `dist/HAQuadrant-Plugin-<version>.zip` and `dist/HAQuadrant-Applet-<version>.zip` as release assets. Make the repository public before expecting LMS to download them; do not upload a placeholder build.
3. In LMS, open `Settings > Manage Plugins > Additional Repositories`, enter `https://github.com/thomaskoopmans/haquadrant/releases/latest/download/repo.xml` once and click Apply. Verify that you trust `thomaskoopmans` before allowing downloads. After later releases, refresh the existing repository/check for updates; do not replace the address with a versioned URL.
4. Install the HAQuadrant server plugin from `Manage Plugins` and restart LMS if prompted.
5. In LMS, open Settings, Plugins, HAQuadrant Screensaver. Configure the HA connection, rotation and screen configuration, then save.
6. On the Touch, open Settings, Advanced, Applet Installer. Select HA Quadrant and install it; restart the Touch if prompted.
7. Select HA Quadrant under Settings, Screensaver.

Adding a self-hosted repository does not add HAQuadrant to Lyrion's central catalog. Central inclusion requires a separate authorized submission to `LMS-Community/lms-plugin-repository` (`include.json`); this build does not make that change.

### Legacy manual installation

For an existing manual setup only, run `bash scripts/build.sh`, copy the complete `server-plugin/HAQuadrant` folder including `AppletDist` into the LMS `Plugins` directory, and restart the LMS add-on. The Touch can then use `http://<lms-ip>:9000/plugins/HAQuadrant/repo.xml` in Applet Installer. This is a compatibility fallback, not the preferred route for new installations.

Values refresh every 60 seconds. Clocks update every second. Tap exits the screensaver.

## Touch preflight and acceptance

`examples/screens.conf` defines five isolated test screens: clock, quadrants, Wattson, Energy and a final quadrant screen with a deliberately missing sensor. Create the four Number helpers from `tests/ha/test_helpers.yaml` first. Do not create `input_number.haquadrant_test_missing`.

Set the LMS rotation to 5 seconds, use `input_number.haquadrant_test_level` as the clock background sensor, and use thresholds 30 and 70. Then run:

```bash
export LMS_URL="http://<lms-ip>:9000"
# Optional when multiple Touch players are connected:
export TOUCH_MAC="<touch-mac>"
python3 tests/touch/preflight.py
```

To validate a hosted official repository instead of the legacy on-LMS endpoint, also run:

```bash
export HAQUADRANT_REPO_URL="https://github.com/thomaskoopmans/haquadrant/releases/latest/download/repo.xml"
export HAQUADRANT_REQUIRE_PLUGIN=1
python3 tests/touch/preflight.py
```

This checks both package downloads and their SHA-1 values. It does not add the repository to LMS or install software. For automated helper and color changes, also set `HA_URL` and `HA_TOKEN` for the dedicated test helpers only. The script restores Level and Value to 50 and Power to 1000 afterwards.

The preflight checks the repository XML, fab4 target, zip sha1, connected Touch, five screen types, numeric `price_level` and legacy clock colors, Wattson color/band data, Energy role order and the missing-sensor fallback. With `HAQUADRANT_REQUIRE_PLUGIN=1`, it also requires and validates the server plugin entry. It does not replace visual acceptance on the physical Touch. Check the Wattson color boundaries, Energy top bar and tiles, rotation, tap behavior, restart recovery and readability at 2 meters.

### Current local verification

The clock-field working tree passed `git diff --check`, 314 Perl tests, the Lua 5.1.5 suite, Python compilation and 21 Python repository tests. The actionable plugin default matches `examples/forecast.conf` byte-for-byte. The final build produced the required four-file flat applet ZIP with SHA-1 `c64502d4545eb3bef82a41a916b6785de6debaf3`; the plugin ZIP SHA-1 is `2d95cbe80538f80fa9c3c3c155dbb232be326289`, and `dist/repo.xml` has SHA-1 `029c6d58d6f969f7d8ca7f1f4743f627cc749dba` with English and Dutch metadata. The XML still uses the reserved `example.invalid` placeholder because `HAQUADRANT_REPO_BASE_URL` was unset, so it is not publishable as built. The final artifact audit passed for package contents, source/lab byte equality, default drift and repository hashes.

The 1.2.4 working tree fixes a screensaver-activation crash found on the physical Touch: `openScreensaver` called `appletManager:getCurrentPlayer()` and `player:getServer()`, methods that do not exist in SqueezePlay, so activation threw before `window:show()` and the screensaver never appeared. `_resolveServerAndPlayer` now uses `appletManager:callService("getCurrentPlayer")` and the player's `slimServer` field, matching the framework API used by ImageViewer and JiveMain. A local Lua 5.1.5 harness with a framework-faithful mock AppletManager reproduced the crash (`attempt to call method 'getCurrentPlayer' (a nil value)` at `HAQuadrantApplet.lua:142`) and passes 43 activation, draw, rotation, tap-close and fallback checks after the fix; `tests/test_repository.py` pins the API contract. The 1.2.4 checks passed: `git diff --check`, 314 Perl tests, the Lua 5.1.5 suite, Python compilation and 22 Python repository tests. The release build with `HAQUADRANT_REPO_BASE_URL` set produced the four-file flat applet ZIP with SHA-1 `baf440a9520c2c17fa3d6155ded4def963ed6a33` and the plugin ZIP with SHA-1 `eede91319dbae55736cf005d586293069effa2b6`; `dist/repo.xml` references the versioned 1.2.4 GitHub URLs and both SHA-1 values match. Physical Touch acceptance of the fix remains pending.

The 1.2.5 working tree aligns server resolution with the Nornode/lms-ha-screensaver reference implementation, verified call-by-call against its applet and skill notes: `_resolveServerAndPlayer` now calls the player's documented `getSlimServer()` method inside pcall instead of reading the `slimServer` field directly, and wraps the `getCurrentPlayer` service call in pcall as well, so a failing service can no longer abort activation before `window:show()`. All other framework calls cross-checked and match the reference. The local harness gained a service-error scenario and passes 48 checks; the 1.2.5 checks passed: `git diff --check`, 314 Perl tests, the Lua 5.1.5 suite, Python compilation and 22 Python repository tests. The release build produced applet ZIP SHA-1 `e33159eaf4ca970be31d9a06b6e2af91c87cd4ab` and plugin ZIP SHA-1 `f5d0125f5d628b006ea9da28a06ca6cd0eb62621` with versioned 1.2.5 URLs in `dist/repo.xml`. Physical Touch acceptance remains pending.

The 1.2.6 working tree fixes the LMS settings page: `basic.html` processed `settings/header.html` (which opens the settings form) but never `settings/footer.html`, which is the include that renders the Save submit button (`name="saveSettings"`), the CSRF token and the closing `</form>` — so the page rendered but could not be saved. The footer include is now present, matching the Nornode reference templates, and `tests/test_repository.py` pins the header/footer contract. Verified against the Lyrion `Slim::Web::Settings` handler and `HTML/EN/settings/footer.html` source, plus the reference plugin's `Settings.pm` (same base class and handler pattern as ours). The 1.2.6 checks passed: `git diff --check`, 314 Perl tests, the Lua 5.1.5 suite, Python compilation and 23 Python repository tests. The release build produced plugin ZIP SHA-1 `663b4d38852e957a5059e2b939c028ba4657a91e` and applet ZIP SHA-1 `e7a401aa3bf1b2977cd4c764a5546f6d5a734972` (applet payload byte-identical to 1.2.5) with versioned 1.2.6 URLs in `dist/repo.xml`. Saving settings in a real LMS remains to be confirmed on the user's server.

The 1.2.7 working tree hardens boot-time screensaver registration after a Touch delisting report: `configureApplet` now falls back to a hardcoded title if the localized strings lookup fails, and retries the idempotent `addScreenSaver` registration once 10 s after boot in case the ScreenSavers service was not ready. Globals used inside the meta (`pcall`, `require`) are captured as locals because the `module()`/`oo.class` sandbox resolves them against the superclass, not `_G` — verified against the real Loop `simple.lua` and caught by the local harness before release. The sandbox-globals repository test now covers the meta too. The applet payload is otherwise unchanged from 1.2.5 (the version reported working on the Touch); the new version/SHA forces a clean re-extraction of the applet files on the device. Checks: `git diff --check`, 314 Perl tests, Lua 5.1.5 suite, 25 Python repository tests, harness 48/48. Release build: applet ZIP SHA-1 `53ed5fb61ea541855662c731b7a8ef1284d68a7a`, plugin ZIP SHA-1 `3d912f438ad6ef9af9484ec0cbd1004ad605ee4a`, versioned 1.2.7 URLs in `dist/repo.xml`.

The 1.2.8 working tree fixes the crash reported on the physical Touch: the screensaver worked for about a minute, then the player restarted into the default screensaver, and standby started the cycle again. Root cause, established from the framework sources plus a harness soak test with the reported configuration: the text-fitting loop rendered a full text surface for every candidate font size, so an unfittable value — the ISO timestamp entity in the third quadrant cell — allocated megabytes per redraw while the jive event loop runs with the garbage collector stopped; the player exhausted its memory about a minute after activation. `_drawFitted` now measures once at the start size and jumps to `Util.fitEstimate`'s estimated fitting size before walking the legacy candidate list, cutting text-surface allocations per redraw from 111 to 20 on the reported configuration without changing any font size, accessibility minimum or text rectangle. The same audit contained every entry point the framework calls without pcall: window listeners are wrapped and ignore late events from a previous window, the Comet response callback is pcall-wrapped, validates the event shape and rejects stale sessions, cleanup is idempotent, redraws are contained, and open/close are wrapped because ScreenSaversApplet invokes them from unprotected listeners. `Util.remainingSeconds` tolerates a missing rotation. Checks: `git diff --check`, 326 Perl tests, Lua 5.1.5 suite, 29 Python repository tests, harness 98/98 including a five-minute soak with the reported configuration, adversarial response shapes and a per-redraw allocation budget. Release build: applet ZIP SHA-1 `bf2a06a72ea37593999df50106e5acdb07a389dd`, plugin ZIP SHA-1 `eead6d6e6495a1b5670cbe82a7998c18155393f5`, versioned 1.2.8 URLs in `dist/repo.xml`. Physical Touch acceptance of the fix remains pending.

The 1.2.9 working tree rebalances the clock screen on request: the two sensor values were too small and the digits too dominant. With fields present the digits now render in a Fibonacci-capped top band (`space.mega`, 144 px) instead of the full body, so the clock steps down from 144 pt to about 119 pt, and the value row grows from 21 px to the Fibonacci display height (55 px) with dedicated `clockFieldLabel`/`clockFieldValue` tokens (21/12 and 55/21), so values render around 45 pt instead of about 17 pt. Labels are unchanged, all dimensions remain Fibonacci tokens, and a clock without fields keeps the legacy full-body rendering pixel-for-pixel. Verified in the native SqueezePlay 9.0.0r1607 lab: the new balance renders correctly, the legacy clock capture is unchanged, memory stays flat and the runner logs no errors. Checks: `git diff --check`, 326 Perl tests, Lua 5.1.5 suite, 29 Python repository tests, harness 98/98. Release build: applet ZIP SHA-1 `f70095d91a8cc20e80a43e5552e5f73608c017aa`, plugin ZIP SHA-1 `1c7140cdbee93373b57242184df8ac8fffb5a4b6`, versioned 1.2.9 URLs in `dist/repo.xml`. Two-meter readability on the physical Touch remains to be confirmed.

The 1.2.10 working tree adds an explicit per-cell color override in the screens configuration. A cell line may name a color in any trailing field (`sensor.meterkast_electricity_meter_current_energy_cost | Huidige kosten | EUR | 2 | green`), use the keyword form (`... | 2 | color | red`), or append it after the thresholds (`... | 2 | 100 | 200 | blue`); valid names mirror the applet color tokens and unknown names are ignored, so existing lines parse exactly as before. The plugin flags the override with `color_override`, and the applet prefers it over derived threshold colors and over the shared relative-price background for that cell in both clock and quadrant cells. Verified in the native lab with a shared price background active: override cells render their configured color while neighboring cells keep following the price score, memory stays flat and the runner logs no errors. Checks: `git diff --check`, 350 Perl tests, Lua 5.1.5 suite, 30 Python repository tests, harness 103/103 including the override scenario. Release build: applet ZIP SHA-1 `d8c95de373a7f85cd78aa883e5568270e9798244`, plugin ZIP SHA-1 `f3caf119e3af7ebc7f038912d09b74543926d080`, versioned 1.2.10 URLs in `dist/repo.xml`.

The isolated SqueezePlay 9.0.0r1607 lab rendered the byte-identical four applet files at 480×272 in `clock-fields-normal.png`, `clock-fields-missing.png`, `clock-fields-legacy.png` and `clock-fields-restored.png`. Visual inspection confirmed `Huidig verbruik 680 W` and `Huidige zonneopbrengst 3200 W` below the unchanged digits, with no clipping. Missing data showed `-- W`; a legacy clock without cells showed no fields. An independent PNG decoder found the normal and legacy `y=0..189` clock regions pixel-identical at the same minute and score, with identical white digit bounds `(49,68)–(433,175)`. The earlier `dutch-comma-normal.png` and `dutch-comma-warning.png` captures also retain the verified quadrant price, usage-cost and red-warning behavior. Plugin tests separately verify decimal commas, `2000 W × 0,25 EUR/kWh = 0,50 EUR/uur`, shared power/retail fetches, clock/solar fetch deduplication, the 30/31 warning boundary, kW normalization, missing/invalid data, zero/negative costs and clock-override independence. The runner logged no draw, capture, command or start errors. The lab locale is NL and finished on the actionable default at score 65, rotation 300 seconds and native clock screen 1 of 2 at `http://127.0.0.1:58792/`; loopback health reported two screens and matching native state. LMS settings and repository metadata are statically tested, but the settings page was not rendered in a real LMS.

These local checks did not publish or deploy anything. Real LMS/Supervisor/HA, the physical Touch, other screen sizes, physical Dutch fitting and two-meter readability remain unaccepted; the Touch preflight was compiled but not run against real LMS/HA.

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
