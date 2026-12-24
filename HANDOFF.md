# HAQuadrant handoff

## Next session focus

Continue from a Mac checkout of `haquadrant`. GitHub Release 1.2.2 is public and its three assets were verified without authentication; Releases 1.2.0 and 1.2.1 remain unchanged. Adding the updated repository to LMS, installing on the Touch and the physical acceptance test require separate explicit authorization. Do not begin by rewriting the architecture.

## Current state

- The initial source import is version 1.2.0.
- The current release is 1.2.2: the Wattson configuration fallback and rotation footer use SqueezePlay localization tokens, with English fallback text unchanged. Its tag points to commit `ddefb94`.
- Release 1.2.1 fixed the `dirname` import in `Plugin.pm`; `t/02-plugin-load.t` covers that load failure. Its tag points to commit `457af44`.
- `scripts/build.sh` now builds the legacy flat applet zip, versioned official plugin and applet packages and `dist/repo.xml`. Without `HAQUADRANT_REPO_BASE_URL`, the XML uses the reserved `example.invalid` placeholder and is not publishable. For a GitHub Releases artifact base URL, the renderer also prints the stable LMS repository URL.
- Creator metadata is `thomaskoopmans`. GitHub Release 1.2.0 is public at `https://github.com/thomaskoopmans/haquadrant/releases/tag/1.2.0`; its tag points to commit `014084c`.
- GitHub Release 1.2.1 is public at `https://github.com/thomaskoopmans/haquadrant/releases/tag/1.2.1`; repository XML: `https://github.com/thomaskoopmans/haquadrant/releases/download/1.2.1/repo.xml`.
- GitHub Release 1.2.2 is public at `https://github.com/thomaskoopmans/haquadrant/releases/tag/1.2.2`; its immutable release XML is `https://github.com/thomaskoopmans/haquadrant/releases/download/1.2.2/repo.xml`.
- The stable LMS repository URL is `https://github.com/thomaskoopmans/haquadrant/releases/latest/download/repo.xml`. It currently resolves to Release 1.2.2 and remains the address to use after future version bumps. The versioned artifact base URL is only for ZIP links inside each release's XML.
- `docs/plugin-best-practices.md` records the primary Lyrion references, practices already present and remaining verification limits.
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
- `bash scripts/build.sh` with the GitHub Release 1.2.0 base URL: passed. Both applet zips contain exactly `HAQuadrantApplet.lua`, `HAQuadrantMeta.lua`, `HAQuadrantUtil.lua` and `strings.txt` at archive root with no directory entries. The plugin zip has the required root metadata and a fresh `AppletDist`; both XML SHA-1 values and GitHub URLs were independently verified. Applet SHA-1: `281d235a92cda1e3aa1c4c1fb7dac04b85fa377e`. Public download verification is recorded in the next section.
- `lua tests/test_util.lua`: not run; no `lua`, `lua5.1`, `lua5.2`, `lua5.3`, `lua5.4` or `luajit` interpreter is installed (`lua`: command not found).
- A read-only LMS query reached the user-supplied endpoint and found one connected `fab4` Touch.
- The automated preflight was attempted with HA helper changes disabled and stopped at HTTP 404 for `/plugins/HAQuadrant/repo.xml`; the repository endpoint is absent on that LMS. No deployment or physical Touch acceptance was performed. `HA_URL` and `HA_TOKEN` were not set. No private network address or player identifier is recorded here.

## Stable repository URL verification — 2026-12-24

- The renderer now derives and prints `https://github.com/thomaskoopmans/haquadrant/releases/latest/download/repo.xml` from a GitHub Releases artifact base URL. The XML still contains the versioned plugin and applet ZIP URLs; no runtime plugin or applet source and no version number changed for this URL-only update.
- `prove -Iserver-plugin t/`: all 83 assertions passed. `python3 tests/test_repository.py`: all 12 tests passed, including stable-URL version independence, versioned artifact links and preflight coverage. Python compilation, `bash -n scripts/build.sh` and the local build passed; the build printed the stable URL.
- A read-only preflight against the public stable URL passed the repository XML, fab4 target and SHA-1 checks for both the applet and server plugin. This verified GitHub redirects and downloads, not the LMS repository refresh itself. No LMS or Touch changes were performed and no new release was created.

## Best-practices 1.2.2 release verification — 2026-12-24

- Primary Lyrion guidance for asynchronous HTTP, packaging, repository metadata and applet/server localization was reviewed and recorded in `docs/plugin-best-practices.md`. The implementation keeps the existing architecture and uses `self:string` for the two previously hard-coded Lua UI strings.
- `prove -Iserver-plugin t/`: passed; all 83 assertions passed. `python3 -m py_compile scripts/render_repository.py tests/test_repository.py tests/touch/preflight.py`: passed. `python3 tests/test_repository.py`: all 11 tests passed, including localization-token coverage. `bash -n scripts/build.sh`: passed.
- `lua tests/test_util.lua`: not run; no Lua interpreter is installed (`lua`: command not found).
- The 1.2.2 candidate built successfully with the matching GitHub Release base URL. Plugin SHA-1: `a26231b20431dc884d30e389aec48b5528d01250`; applet SHA-1: `802a7aafefe31fca93339c23bc61559fc86917b0`. Independent checks confirmed the flat four-file applet, plugin root metadata, fresh embedded applet, versions, XML URLs and hashes.
- With explicit authorization, the release commit was pushed as `ddefb94`; tag `1.2.2` points to the same commit. Release: `https://github.com/thomaskoopmans/haquadrant/releases/tag/1.2.2`. All three assets were downloaded without a GitHub token and matched the local bytes; public XML, SHA-1, package layout, versions and localization contents were verified. Existing Releases 1.2.0 and 1.2.1 were not changed. No LMS or Touch changes were performed.

## Bugfix 1.2.1 release verification — 2026-12-24

- LMS logged that `dirname` was incorrectly imported from `File::Spec::Functions` at `Plugin.pm:7`. The fix imports `dirname` from `File::Basename` and keeps `catfile` in `File::Spec::Functions`.
- `prove -Iserver-plugin t/`: all 83 assertions passed, including the new real `Plugin.pm` load test. A negative control with the old import failed with the same export error. `python3 tests/test_repository.py`: all 10 tests passed.
- The GitHub Release 1.2.1 candidate built successfully. Plugin SHA-1: `d831ac43225127c1c824de0a334e26096cef635c`; applet SHA-1: `281d235a92cda1e3aa1c4c1fb7dac04b85fa377e`. The fixed import, version, XML URLs, package layouts and embedded applet were independently verified inside the artifacts.
- With explicit authorization, `main` was pushed as `457af44`; tag `1.2.1` points to the same commit. Release: `https://github.com/thomaskoopmans/haquadrant/releases/tag/1.2.1`. All three assets were downloaded without a GitHub token and matched the local bytes; the corrected import was verified inside the public plugin zip. Existing Release 1.2.0 was not changed. No LMS or Touch changes were performed.

## GitHub Release verification — 2026-12-24

- With explicit authorization, `main` was pushed as `014084c`; tag `1.2.0` points to the same commit and the repository was changed from private to public.
- Release: `https://github.com/thomaskoopmans/haquadrant/releases/tag/1.2.0`. Repository XML: `https://github.com/thomaskoopmans/haquadrant/releases/download/1.2.0/repo.xml`.
- `repo.xml`, `HAQuadrant-Plugin-1.2.0.zip` and `HAQuadrant-Applet-1.2.0.zip` were downloaded without a GitHub token and matched the local bytes. Plugin SHA-1: `a15a10f2e92febecc9f0570a531242ea4e4f343e`; applet SHA-1: `281d235a92cda1e3aa1c4c1fb7dac04b85fa377e`. Plugin root files, flat applet layout and the embedded applet were also verified.
- No LMS repository addition or installation, Touch installation or acceptance, and no central Lyrion `include.json` change was performed.

## Not verified

- The Lua tests were not executed because no Lua interpreter or Lua parser was available.
- Release 1.2.2 has not been loaded into LMS; the 1.2.1 load fix has not been confirmed in the real LMS either. Supervisor authentication, asynchronous LMS callbacks and the applet installer were not exercised end to end.
- The public GitHub artifacts were downloaded and verified, but the Lyrion server-plugin installer and Touch applet installer have not been exercised end to end.
- The stable latest repository URL passed the standalone download preflight, but LMS's own repository refresh after a subsequent version bump has not been tested on the real server.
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

1. After subsequent changes, run the local commands in `README.md` and keep `AGENTS.md` and this handoff synchronized.
2. After separate explicit authorization, set LMS `Settings > Manage Plugins > Additional Repositories` once to `https://github.com/thomaskoopmans/haquadrant/releases/latest/download/repo.xml` and install the server plugin. After future version bumps, refresh the existing repository/check for updates instead of changing the address. Versioned URLs remain available for historical releases.
3. Install the applet on the Touch and configure `examples/screens.conf` with the helpers from `tests/ha/test_helpers.yaml`.
4. Execute the automated preflight with `HAQUADRANT_REPO_URL` and `HAQUADRANT_REQUIRE_PLUGIN=1`.
5. Perform the visual acceptance matrix in `README.md` and record actual results and remaining limitations here or in a repository issue. Do not mark Touch acceptance as passed until it has physically run.

## Suggested skills

- `diagnosing-bugs`: use for LMS, Home Assistant, SqueezePlay or Touch failures. Reproduce first and separate server fetch errors from rendering errors.
- `code-review`: use after the first Mac changes to check both the repository rules in `AGENTS.md` and the behavior promised in `README.md`.
- `canvas`: use only when the original design document also needs to be updated. The checked-out repository is the source for code changes.
- `research`: use when current Home Assistant, Lyrion or SqueezePlay API facts are needed from primary documentation.

## References and data handling

- `README.md`: build, configuration, deployment, preflight and reference links.
- `docs/plugin-best-practices.md`: primary Lyrion guidance, implemented practices and remaining acceptance limits.
- `AGENTS.md`: stable engineering constraints and test workflow.
- `examples/screens.conf` and `tests/ha/test_helpers.yaml`: isolated acceptance setup.
- `tests/touch/preflight.py`: real LMS/Touch preflight when configured with environment variables.
- `scripts/render_repository.py` and `tests/test_repository.py`: official package/XML generation and validation.

No real HA token, LMS credential or private network address is intentionally included. The IP address and MAC address in the preflight documentation are placeholders. Keep it that way. Do not add personal energy-consumption data or real credentials to the repository.
