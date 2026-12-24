# HAQuadrant handoff

## Next session focus

Continue from a Mac checkout of `haquadrant`. GitHub Releases on `thomaskoopmans/haquadrant` is the selected hosting route. The 1.2.0 release candidate is built and verified locally; publication is authorized but is not yet recorded as completed here. Adding the repository to LMS and the physical Touch acceptance test require separate explicit authorization. Do not begin by rewriting the architecture.

## Current state

- The initial source import is version 1.2.0.
- `scripts/build.sh` now builds the legacy flat applet zip, versioned official plugin and applet packages and `dist/repo.xml`. Without `HAQUADRANT_REPO_BASE_URL`, the XML uses the reserved `example.invalid` placeholder and is not publishable.
- Creator metadata is `thomaskoopmans`. The local candidate uses the GitHub Release 1.2.0 download URLs; publication status is recorded only after verification.
- The plugin supports `quadrants`, `clock`, `wattson` and `energy` in one config-driven rotation. Configurations without a type remain `quadrants`.
- `examples/screens.conf` contains the isolated five-screen test rotation: clock, quadrants, Wattson, Energy and a final quadrant screen with a missing sensor.
- `AGENTS.md` contains the stable contributor and deployment rules. `README.md` contains installation, configuration and acceptance instructions.
- The original design canvas was used as the source for the code blocks. This repository is the editable source copy for Mac development.

## Verified in the authoring environment

- All 81 Perl assertions passed. Temporary local shims were used because `Test::More` and `Time::Local` were absent. Those shims are not part of this repository.
- `python3 -m py_compile tests/touch/preflight.py` passed.
- `bash -n scripts/build.sh` passed.
- `bash scripts/build.sh` passed. The resulting applet zip contains four files at archive root and no directory entries.
- The five-screen mock preflight passed in both no-token and HA-helper-change modes. It covered the Wattson test values 400, 500, 600, 1000, 1200, 1500 and 2000, all five color bands, Energy role order, the missing-sensor result and restoration of Level, Value and Power.

The mock preflight validates the Python script and its expectations only. It does not execute the real Perl plugin, the Lua applet or SqueezePlay.

## Local re-check — 2026-12-24

- `prove -Iserver-plugin t/`: passed; all 81 assertions passed.
- `python3 -m py_compile scripts/render_repository.py tests/test_repository.py tests/touch/preflight.py`: passed.
- `python3 tests/test_repository.py`: passed; all 10 tests passed, including a clean temporary-checkout build integration test and legacy/official preflight coverage.
- `bash scripts/build.sh` with the GitHub Release 1.2.0 base URL: passed. Both applet zips contain exactly `HAQuadrantApplet.lua`, `HAQuadrantMeta.lua`, `HAQuadrantUtil.lua` and `strings.txt` at archive root with no directory entries. The plugin zip has the required root metadata and a fresh `AppletDist`; both XML SHA-1 values and GitHub URLs were independently verified. Applet SHA-1: `281d235a92cda1e3aa1c4c1fb7dac04b85fa377e`. Publication had not yet run at this re-check.
- `lua tests/test_util.lua`: not run; no `lua`, `lua5.1`, `lua5.2`, `lua5.3`, `lua5.4` or `luajit` interpreter is installed (`lua`: command not found).
- A read-only LMS query reached the user-supplied endpoint and found one connected `fab4` Touch.
- The automated preflight was attempted with HA helper changes disabled and stopped at HTTP 404 for `/plugins/HAQuadrant/repo.xml`; the repository endpoint is absent on that LMS. No deployment or physical Touch acceptance was performed. `HA_URL` and `HA_TOKEN` were not set. No private network address or player identifier is recorded here.

## Not verified

- The Lua tests were not executed because no Lua interpreter or Lua parser was available.
- The real plugin was not loaded into LMS. Supervisor authentication, asynchronous LMS callbacks and the applet installer were not exercised end to end.
- The hosted official Lyrion repository, server-plugin installer and Touch applet installer have not been exercised end to end.
- No physical Touch test was run. Rendering, font fitting, rotation, tap handling, restart recovery and readability at 2 meters still require acceptance on the device.
- The REUK Wattson page blocked automated access. Wattson is an approximation based on available search results and CNET, not a verified reproduction of the original device.

Expect at least one debug cycle on the first real LMS/Touch run, especially around SqueezePlay API compatibility and font metrics.

## Decisions to preserve

- Options 3 and 4 are new screen types in the existing configuration, not separate buttons in the LMS settings page.
- Wattson accepts one power cell and implements numeric value plus color. It does not implement the original device's separate numbers-only, colors-only and low-power submodes.
- Energy uses four positional cells: left primary, right primary, balance and temperature. The primary tiles are not domain-hard-coded, so solar helpers are valid.
- Energy reads current HA entity states through REST. It does not scrape HA Energy frontend cards or consume dashboard WebSocket data. Daily cost and balance helpers are required for euro values.
- Wattson starts at 112 point with a 64 point minimum. Energy primary values start at 64 point with a 36 point minimum. The footer is 18 point. These values are deliberate 2-meter accessibility choices.
- Generated applet zips are build outputs, not source files. The zip must stay flat.
- Official repository artifacts are local build outputs. Publishing, central `include.json` changes and adding a repository to LMS require separate explicit authorization and owner verification. The legacy on-LMS endpoint remains for backward compatibility.

See `README.md` for the full configuration contract and `AGENTS.md` for change constraints.

## Next actions

1. On the Mac, check the prerequisites and run the local commands in `README.md`: Perl tests, Lua tests, Python syntax checks, repository tests and the package build.
2. Inspect both zip layouts and `dist/repo.xml`; keep `AGENTS.md` and this handoff synchronized with subsequent changes.
3. Complete the authorized GitHub Release 1.2.0 publication and record the verified public URLs and actual result in this handoff.
4. Add the repository URL under LMS `Settings > Manage Plugins > Additional Repositories`, install the server plugin and Touch applet, then run `examples/screens.conf` with the helpers from `tests/ha/test_helpers.yaml`.
5. Execute the automated preflight with `HAQUADRANT_REPO_URL` and `HAQUADRANT_REQUIRE_PLUGIN=1`, followed by the visual acceptance matrix in `README.md`. Record actual results and remaining limitations here or in a repository issue. Do not mark Touch acceptance as passed until it has physically run.

## Suggested skills

- `diagnosing-bugs`: use for LMS, Home Assistant, SqueezePlay or Touch failures. Reproduce first and separate server fetch errors from rendering errors.
- `code-review`: use after the first Mac changes to check both the repository rules in `AGENTS.md` and the behavior promised in `README.md`.
- `canvas`: use only when the original design document also needs to be updated. The checked-out repository is the source for code changes.
- `research`: use when current Home Assistant, Lyrion or SqueezePlay API facts are needed from primary documentation.

## References and data handling

- `README.md`: build, configuration, deployment, preflight and reference links.
- `AGENTS.md`: stable engineering constraints and test workflow.
- `examples/screens.conf` and `tests/ha/test_helpers.yaml`: isolated acceptance setup.
- `tests/touch/preflight.py`: real LMS/Touch preflight when configured with environment variables.
- `scripts/render_repository.py` and `tests/test_repository.py`: official package/XML generation and validation.

No real HA token, LMS credential or private network address is intentionally included. The IP address and MAC address in the preflight documentation are placeholders. Keep it that way. Do not add personal energy-consumption data or real credentials to the repository.
