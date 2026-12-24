# HAQuadrant handoff

## Next session focus

Continue from a Mac checkout of the private `haquadrant` repository. Start with the local checks in `README.md`, then deploy to the existing LMS/Home Assistant add-on and perform the physical Touch acceptance test. Do not begin by rewriting the architecture.

## Current state

- The initial source import is version 1.2.0.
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

## Not verified

- The Lua tests were not executed because no Lua interpreter or Lua parser was available.
- The real plugin was not loaded into LMS. Supervisor authentication, asynchronous LMS callbacks and the applet installer were not exercised end to end.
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

See `README.md` for the full configuration contract and `AGENTS.md` for change constraints.

## Next actions

1. On the Mac, check the prerequisites and run the four local commands in `README.md`: Perl tests, Lua tests, Python syntax check and the flat-zip build.
2. Review the initial commit and keep `AGENTS.md` and this handoff synchronized with any subsequent changes.
3. Deploy `server-plugin/HAQuadrant`, including the generated `AppletDist`, to the LMS plugins directory of the HA add-on. Restart LMS and install the applet on the Touch.
4. Run `examples/screens.conf` with the helpers from `tests/ha/test_helpers.yaml`, then execute the automated preflight and the visual acceptance matrix in `README.md`.
5. Record actual results and any remaining limitations in this handoff or in a repository issue. Do not mark the Touch acceptance as passed until it has physically run.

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

No real HA token, LMS credential or private network address is intentionally included. The IP address and MAC address in the preflight documentation are placeholders. Keep it that way. Do not add personal energy-consumption data or real credentials to the repository.
