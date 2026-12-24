# HAQuadrant

HAQuadrant is an LMS server plugin plus a SqueezePlay applet for the Squeezebox Touch (fab4, 480x272). It rotates configurable screens and reads live values from Home Assistant.

Version 1.2.2 provides four screen types:

1. `quadrants`: four values with optional green, orange and red thresholds. This remains the default for existing configurations.
2. `clock`: a 24-hour clock without seconds and with a configurable price-colored background.
3. `wattson`: one large power value, a five-segment gauge and a blue-to-red color scale.
4. `energy`: a photo-inspired dashboard with local time, temperature, two large primary values and a balance line.

Wattson and Energy use large, high-contrast text for reading at approximately 2 meters.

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

The repository tests also check that applet localization tokens have English definitions in `strings.txt`. See `docs/plugin-best-practices.md` for the primary Lyrion references, the practices already implemented and the remaining real-device acceptance limits.

The build creates:

- `dist/HAQuadrant.zip`: the legacy flat applet zip, also copied to `server-plugin/HAQuadrant/AppletDist/HAQuadrant.zip`.
- `dist/HAQuadrant-Plugin-<version>.zip`: the server plugin with `Plugin.pm` and `install.xml` at archive root, including `AppletDist` for the legacy endpoint.
- `dist/HAQuadrant-Applet-<version>.zip`: a byte-identical, versioned copy of the flat applet zip for the hosted repository.
- `dist/repo.xml`: official Lyrion XML with both plugin and applet entries, download URLs and SHA-1 values.

The applet zip must remain flat: all four files at archive root and no directory entries. `scripts/build.sh` and the renderer check this because directory entries can hang the SqueezePlay applet installer.

Without configuration, `dist/repo.xml` uses the reserved `https://example.invalid/haquadrant` placeholder and is deliberately not publishable. For the selected GitHub Releases route, use a tag that matches the plugin version for the **artifact** base URL:

```bash
HAQUADRANT_REPO_BASE_URL="https://github.com/thomaskoopmans/haquadrant/releases/download/1.2.2" bash scripts/build.sh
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
entity | label | unit | decimals | low | high
```

- `entity`: a Home Assistant entity ID or `virtual.cheap_countdown`.
- `label`: short text above the value.
- `unit`: text below the value. If empty, the sensor unit is used.
- `decimals`: digits after the decimal point; the default is 1.
- `low` and `high`: optional thresholds. Quadrants use low-is-cheap green/orange/red colors. Wattson uses them for its blue-to-red scale. Energy ignores them for its fixed accent colors.
- Quadrants and Energy accept at most four cells. Wattson accepts up to one power cell. Extra cells are ignored.

### Wattson

Wattson defaults to thresholds 300 and 3000 in the power sensor's unit. Use W thresholds for a W sensor or kW thresholds for a kW sensor.

| Value | Color | Band |
| --- | --- | --- |
| At or below low | blue | 0 |
| Lower intermediate range | cyan | 1 |
| Middle range | purple | 2 |
| Upper intermediate range | magenta | 3 |
| At or above high | red | 4 |

The value starts at 112 point and shrinks no further than 64 point. The five gauge segments are 22 pixels high. This is one numeric-plus-color mode, not a reproduction of the original device's separate numbers-only, colors-only and low-power submodes.

The requested REUK page blocked automated access during authoring. The color sequence is therefore an approximation based on available search results and the CNET review, not a verified copy of the original device.

### Energy

Energy uses four positional cells:

1. Left primary tile, normally electricity today.
2. Right primary tile, normally gas today.
3. Balance line.
4. Temperature in the top-right corner. The top-left clock comes from the Touch.

The primary tiles are not hard-coded to a domain, so a solar-production helper can be used in either position. Primary values start at 64 point and shrink no further than 36 point.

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

The preflight checks the repository XML, fab4 target, zip sha1, connected Touch, five screen types, Wattson color/band data, Energy role order and the missing-sensor fallback. With `HAQUADRANT_REQUIRE_PLUGIN=1`, it also requires and validates the server plugin entry. It does not replace visual acceptance on the physical Touch. Check the Wattson color boundaries, Energy top bar and tiles, rotation, tap behavior, restart recovery and readability at 2 meters.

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
