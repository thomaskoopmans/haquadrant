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
   python3 -m py_compile tests/touch/preflight.py
   bash scripts/build.sh
   ```

5. Inspect the zip listing and confirm that it contains only `HAQuadrantApplet.lua`, `HAQuadrantMeta.lua`, `HAQuadrantUtil.lua` and `strings.txt` at archive root.
6. If LMS, Home Assistant or a Touch is available, run the preflight and the visual acceptance matrix. Report exactly which checks ran and which did not.

## Test and debugging guidance

- `t/01-util.t` covers parsing, threshold colors, Wattson bands, value formatting, HA configuration and countdown calculations.
- `tests/test_util.lua` covers pure colors, screen geometry, Wattson segments, Energy layout and text helpers.
- `tests/touch/preflight.py` checks the real LMS JSON-RPC contract when pointed at a real LMS. A mock server validates the script only; it does not execute the Perl plugin or Lua renderer.
- Use LMS logging category `plugin.haquadrant` for server-side failures. Separate fetch/authentication failures from applet rendering failures before changing code.
- After applet changes, rebuild the zip, restart the LMS add-on and reinstall the applet on the Touch so the sha1 matches.

## Deployment boundary

Development can happen on macOS or another workstation. Deployment still requires copying `server-plugin/HAQuadrant`, including the generated `AppletDist`, into the LMS plugins directory of the HA add-on. The physical Touch remains the acceptance device for rendering, rotation, tap handling, restart recovery and 2-meter readability.

Do not publish, deploy, delete repositories or change shared systems without explicit authorization for that action.
