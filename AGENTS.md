# AGENTS.md

## Project scope

HAQuadrant consists of two cooperating runtimes:

- `server-plugin/HAQuadrant/`: Perl code running inside LMS. It resolves Home Assistant authentication, fetches entity states asynchronously, parses the screen configuration and exposes the `haquadrant/screens` JSON-RPC endpoint.
- `radio-applet/HAQuadrant/`: Lua code running in SqueezePlay on the Squeezebox Touch. It rotates screens and renders quadrants, clock, Wattson and Energy layouts.

Read `README.md` for the user-facing configuration and deployment contract. Read `HANDOFF.md` for transient implementation status and the next acceptance steps. This file is the stable contributor contract; the handoff is not a substitute for it.

## Non-negotiable constraints

- Preserve backward compatibility. A configuration without an explicit type must remain `quadrants`.
- Keep the four screen types config-driven: `quadrants`, `clock`, `wattson` and `energy`. Do not replace them with a separate hard-coded rotation.
- Keep the applet compatible with the old SqueezePlay Lua environment. Avoid Lua 5.2+ syntax and new module dependencies. `HAQuadrantUtil.lua` must remain free of Jive imports so its pure helpers can be tested with plain Lua.
- Keep the generated applet zip flat. Never add directory entries or edit the zip directly. Run `scripts/build.sh` after changing applet files.
- Keep official Lyrion repository artifacts generated, not hand-edited: plugin metadata at plugin-zip root, applet files at applet-zip root, and matching SHA-1 values in `dist/repo.xml` for both extensions.
- Do not store sensor values, HA tokens, LMS credentials or other secrets in radio settings, flash, source files or test fixtures. Use environment variables for local preflight credentials.
- Treat Home Assistant states and forecast attributes as untrusted input. Missing, unknown, unavailable and malformed values must produce the documented fallback rather than crash the plugin or applet.
- Do not claim that the Energy screen reads HA Energy frontend cards or WebSocket data. It reads current entity states through REST. Euro values require suitable daily cost or balance helpers.
- Keep Wattson parsing, color bands and Lua colors in sync. Update both Perl and Lua tests when changing thresholds, band boundaries or layout helpers.
- Energy cell positions are a layout contract: left primary, right primary, balance, temperature. Do not hard-code the primary tiles to electricity or gas; solar helpers are valid.
- The large fonts, high contrast and minimal footer are intentional accessibility requirements for reading at 2 meters. Do not reduce them without a physical Touch check.

## Development workflow

1. Inspect the current files before editing. Preserve unrelated user changes.
2. Make the smallest targeted change that satisfies the request. Keep generated files out of source edits.
3. Update the relevant tests and documentation in the same change.
4. Run the local checks from the repository root:

   ```bash
   prove -Iserver-plugin t/
   lua tests/test_util.lua
   lua tests/applet_harness/run.lua
   python3 -m py_compile scripts/render_repository.py tests/test_repository.py tests/touch/preflight.py
   python3 tests/test_repository.py
   bash scripts/build.sh
   ```

5. Inspect all package listings. Confirm both applet zips contain only `HAQuadrantApplet.lua`, `HAQuadrantMeta.lua`, `HAQuadrantUtil.lua` and `strings.txt` at archive root with no directory entries. Confirm the plugin zip has `Plugin.pm` and `install.xml` at root, then parse `dist/repo.xml` and verify both SHA-1 values.
6. If LMS, Home Assistant or a Touch is available, run the preflight and the visual acceptance matrix. Report exactly which checks ran and which did not.

## Test and debugging guidance

- `t/01-util.t` covers parsing, threshold colors, Wattson bands, value formatting, HA configuration and countdown calculations.
- `t/02-plugin-load.t` loads the real `Plugin.pm` with minimal LMS shims and covers load-time imports and the applet path.
- `tests/test_util.lua` covers pure colors, screen geometry, Wattson segments, Energy layout and text helpers.
- `tests/applet_harness/run.lua` loads the real meta and applet against a framework-faithful mock (sandbox globals, `class.log` injection, WINDOW_ACTIVE on show, pcall-wrapped repeating timers, bare Comet callbacks) and drives boot registration, activation, a five-minute soak with poll/rotation, adversarial response shapes, lifecycle torture and a per-redraw text-surface budget. The `tests/applet_harness/applets` symlink maps the device's `applets/` require path to `radio-applet/`.
- `tests/test_repository.py` covers official repository XML, package layout, SHA-1 values, legacy/official preflight XML reading and applet localization-token coverage.
- `docs/plugin-best-practices.md` records the primary Lyrion references, practices already present and remaining real-device verification.
- `tests/touch/preflight.py` checks the real LMS JSON-RPC contract when pointed at a real LMS. A mock server validates the script only; it does not execute the Perl plugin or Lua renderer.
- Use LMS logging category `plugin.haquadrant` for server-side failures. Separate fetch/authentication failures from applet rendering failures before changing code.
- After applet changes, rebuild all repository artifacts. After an authorized repository update, restart LMS and reinstall the applet on the Touch so the sha1 matches.

## Deployment boundary

Development can happen on macOS or another workstation. Deployment uses the official Lyrion repository route: build the versioned plugin and applet packages plus `dist/repo.xml`, publish them only after explicit authorization, add the repository URL under LMS `Settings > Manage Plugins > Additional Repositories`, then install the server plugin and Touch applet. The selected hosting route is a public GitHub Release whose tag matches the plugin version; LMS downloads without GitHub credentials. Configure LMS once with `https://github.com/thomaskoopmans/haquadrant/releases/latest/download/repo.xml`. Keep the versioned artifact base URL for the ZIP links inside each release's XML: the stable latest URL selects the newest XML, while versioned ZIP filenames prevent LMS cache reuse across upgrades. A version bump must not require changing the LMS repository address. Copying `server-plugin/HAQuadrant` into the LMS plugins directory is a legacy fallback, not the preferred route. The physical Touch remains the acceptance device for rendering, rotation, tap handling, restart recovery and 2-meter readability.

Do not publish, deploy, delete repositories or change shared systems without explicit authorization for that action.
