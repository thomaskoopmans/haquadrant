# HAQuadrant handoff

## Next session focus

Continue from a Mac checkout of `haquadrant`. Release 1.2.3 is public and the stable repository URL has been verified with all three assets. Public Releases 1.2.0, 1.2.1 and 1.2.2 remain unchanged. The next acceptance step is a real LMS refresh/install and physical Touch test, each requiring separate explicit authorization. No LMS repository, LMS plugin, physical Touch or central Lyrion `include.json` has been changed. The unrelated untracked `Squeezelite.app/` must be preserved. Do not begin by rewriting the architecture.

## Current state

- The initial source import is version 1.2.0.
- Release 1.2.3 fixes three SqueezePlay compatibility defects in `HAQuadrantApplet.lua` and `HAQuadrantUtil.lua`, with regression coverage in `tests/test_util.lua` and `tests/test_repository.py`. Its tag points to commit `181384d01309ed86f68957d584a4cb35785d6c3a76393ff271bf237872d28ff2`.
- Release 1.2.2 localized the Wattson configuration fallback and rotation footer with SqueezePlay string tokens. Its tag points to commit `ddefb94`; its public asset digests were rechecked after the 1.2.3 release and are unchanged.
- Release 1.2.1 fixed the `dirname` import in `Plugin.pm`; `t/02-plugin-load.t` covers that load failure. Its tag points to commit `457af44`.
- `scripts/build.sh` now builds the legacy flat applet zip, versioned official plugin and applet packages and `dist/repo.xml`. Without `HAQUADRANT_REPO_BASE_URL`, the XML uses the reserved `example.invalid` placeholder and is not publishable. For a GitHub Releases artifact base URL, the renderer also prints the stable LMS repository URL.
- Creator metadata is `thomaskoopmans`. GitHub Release 1.2.0 is public at `https://github.com/thomaskoopmans/haquadrant/releases/tag/1.2.0`; its tag points to commit `014084c`.
- GitHub Release 1.2.1 is public at `https://github.com/thomaskoopmans/haquadrant/releases/tag/1.2.1`; repository XML: `https://github.com/thomaskoopmans/haquadrant/releases/download/1.2.1/repo.xml`.
- GitHub Release 1.2.2 is public at `https://github.com/thomaskoopmans/haquadrant/releases/tag/1.2.2`; its immutable release XML is `https://github.com/thomaskoopmans/haquadrant/releases/download/1.2.2/repo.xml`.
- GitHub Release 1.2.3 is public at `https://github.com/thomaskoopmans/haquadrant/releases/tag/1.2.3`; its immutable release XML is `https://github.com/thomaskoopmans/haquadrant/releases/download/1.2.3/repo.xml` and its artifact base URL is `https://github.com/thomaskoopmans/haquadrant/releases/download/1.2.3/`.
- The stable LMS repository URL is `https://github.com/thomaskoopmans/haquadrant/releases/latest/download/repo.xml`. It was downloaded without credentials after publication and served the same 1.2.3 XML as the versioned and local files. The LMS repository address does not change after future version bumps; the versioned artifact base URL is only for ZIP links inside each release's XML.
- `docs/plugin-best-practices.md` records the primary Lyrion references, practices already present and remaining verification limits.
- The plugin supports `quadrants`, `clock`, `wattson` and `energy` in one config-driven rotation. Configurations without a type remain `quadrants`.
- `examples/screens.conf` contains the isolated five-screen test rotation: clock, quadrants, Wattson, Energy and a final quadrant screen with a missing sensor.
- `AGENTS.md` contains the stable contributor and deployment rules. `README.md` contains installation, configuration and acceptance instructions.
- The original design canvas was used as the source for the code blocks. This repository is the editable source copy for Mac development.

## SqueezePlay emulator fix verification — 2026-12-25

- A native arm64 SqueezePlay 9.0.0r1607 emulator ran with an isolated home and synthetic data only. It reproduced `attempt to call global 'type' (a nil value)`, a locale table passed to `Surface:drawText`, and severe Wattson/Energy overpainting. Bundled `Surface.lua` documents `filledRectangle(x1, y1, x2, y2, color)`: the applet had passed width and height in several calls, so rectangles covered text.
- The fix explicitly captures old-sandbox globals, normalizes text with `tostring` before `drawText`, and routes every applet rectangle through pure `Util.fillRect`, which converts `x/y/w/h` to inclusive end coordinates. `HAQuadrantUtil.lua` still has no Jive imports. DebugRunner, emulator hooks and mock services remain outside the repository.
- Clock, quadrants, Wattson, Energy, the empty-Wattson fallback and a repeated clock were captured and visually inspected. A final run used the exact four files extracted from `dist/HAQuadrant.zip`; it completed without draw/start/capture errors. Quadrants, Wattson and fallback PNG SHA-256 values were identical to the earlier verified good run.
- The real `_fetchFromServer` and SqueezePlay Comet JSON client were tested against an isolated synthetic localhost service. Two requests arrived in one batch and responses were deliberately returned in order `[2, 1]`; only the newest `mode=supervisor`, rotation 7 and five-screen payload was accepted. A response without `data` cleared screens, a valid response restored them, and a missing server cleared screens. Request player/command arguments matched the synthetic contract. This does not prove real Supervisor authentication.
- Rotation advanced `1 → 2 → 3 → 1`. A real queued mouse-press closed the window and stopped both timers. Warm reopen restored screen 1 and new timers; a full emulator process restart also opened and rendered correctly. Screensaver registration, `closeScreensaver` and menu name `HA Quadrant` were confirmed.
- Local checks passed: `prove -Iserver-plugin t/` (83 assertions), `tests/test_util.lua` with a temporary Lua 5.1.5 interpreter under `/tmp`, Python compilation, `python3 tests/test_repository.py` (15 tests), `bash -n scripts/build.sh`, `git diff --check` and `bash scripts/build.sh`. No system-wide Lua installation was made.
- The 1.2.3 candidate was built with the matching GitHub Release base URL. Plugin SHA-1: `ea7fb14cf3b73c4cf30e63bd9179aa049a43730d`; applet SHA-1: `00b6e2793b0942c7a7e6c43e202ec6d7ba0983e2`; applet SHA-256: `d7c246f2e54ea625f5b65d5dc71b4a3abdf93b28a6fa349ebc8dd80082ec4789`; `repo.xml` SHA-1: `f36bea16f05f97d53ef62e3eb59b6392efcde86d`. The XML contains versioned 1.2.3 URLs and the build printed the stable LMS URL. The applet contains exactly four flat files, byte-identical to source, and the plugin embeds the same applet ZIP. Its payload is identical to the emulator-tested payload; only local ZIP access-time metadata differs between builds.

## Release 1.2.3 publication verification — 2026-12-25

- With explicit publication authorization, commit `181384d01309ed86f68957d584a4cb35785d6c3a76393ff271bf237872d28ff2` was pushed to `main` and tagged `1.2.3`. Remote `main` and the tag both resolve to that commit. Release: `https://github.com/thomaskoopmans/haquadrant/releases/tag/1.2.3`, marked **Latest**, not draft and not prerelease.
- The release contains exactly three uploaded assets: `repo.xml` (1325 bytes), `HAQuadrant-Plugin-1.2.3.zip` (17533 bytes) and `HAQuadrant-Applet-1.2.3.zip` (6882 bytes). Their public SHA-256 digests match the local candidate. Plugin SHA-1: `ea7fb14cf3b73c4cf30e63bd9179aa049a43730d`; applet SHA-1: `00b6e2793b0942c7a7e6c43e202ec6d7ba0983e2`; `repo.xml` SHA-1: `f36bea16f05f97d53ef62e3eb59b6392efcde86d`.
- The stable `releases/latest/download/repo.xml` URL and all versioned assets were downloaded without GitHub credentials. Stable XML is byte-identical to the versioned and local XML; both public ZIPs are byte-identical to the candidate. Independent checks confirmed XML URLs and SHA-1 values, version 1.2.3, fab4 targeting, the four-file flat applet, plugin metadata, the embedded applet and equality with the emulator-tested payload.
- The project repository preflight passed against the stable URL: applet 6882 bytes and server plugin 17533 bytes, including fab4 and SHA-1 checks. All three Release 1.2.2 asset digests were rechecked and remain unchanged. No LMS, Touch or central `include.json` change was performed.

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

- No system Lua interpreter is installed; the Lua tests passed only with the temporary Lua 5.1.5 interpreter described above.
- Public Releases 1.2.2 and 1.2.3 have not been loaded into the real LMS. Real Supervisor authentication, real LMS asynchronous callbacks and the applet installer were not exercised end to end; the emulator used an isolated synthetic service.
- The public GitHub artifacts were downloaded and verified, but the Lyrion server-plugin installer and Touch applet installer have not been exercised end to end. Release 1.2.3 has not been installed anywhere outside the temporary emulator.
- The stable latest repository URL passed the public 1.2.3 download preflight, but LMS's own repository refresh to 1.2.3 has not been tested on the real server.
- No physical Touch test was run. The emulator covered rendering, rotation, tap handling and restart recovery, but physical font fitting, non-English text and readability at 2 meters still require acceptance on the device.
- Emulator visual acceptance was at 480×272 only. Energy tile text offsets are fixed for that geometry; other repository target sizes have not been visually verified and may need layout work before support is claimed for them.
- The REUK Wattson page blocked automated access. Wattson is an approximation based on available search results and CNET, not a verified reproduction of the original device.

Expect at least one debug cycle on the first real LMS/Touch run, especially around SqueezePlay API compatibility and font metrics.

## Decisions to preserve

- Options 3 and 4 are new screen types in the existing configuration, not separate buttons in the LMS settings page.
- Wattson accepts one power cell and implements numeric value plus color. It does not implement the original device's separate numbers-only, colors-only and low-power submodes.
- Energy uses four positional cells: left primary, right primary, balance and temperature. The primary tiles are not domain-hard-coded, so solar helpers are valid.
- Energy reads current HA entity states through REST. It does not scrape HA Energy frontend cards or consume dashboard WebSocket data. Daily cost and balance helpers are required for euro values.
- Wattson starts at 112 point with a 64 point minimum. Energy primary values start at 64 point with a 36 point minimum. The footer is 18 point. These values are deliberate 2-meter accessibility choices.
- Generated applet zips are build outputs, not source files. The zip must stay flat.
- Old SqueezePlay sandbox globals must be captured explicitly. Locale results must be normalized before C text APIs. SqueezePlay rectangles use inclusive end coordinates; keep all applet rectangle drawing on `Util.fillRect` rather than reintroducing direct width/height calls.
- Official repository artifacts are local build outputs. Publishing, central `include.json` changes and adding a repository to LMS require separate explicit authorization and owner verification. The legacy on-LMS endpoint remains for backward compatibility.

See `README.md` for the full configuration contract and `AGENTS.md` for change constraints.

## Next actions

1. After separate explicit authorization, set LMS `Settings > Manage Plugins > Additional Repositories` once to `https://github.com/thomaskoopmans/haquadrant/releases/latest/download/repo.xml` if it is not already present, refresh to 1.2.3 and install the server plugin. After future version bumps, refresh the existing repository/check for updates instead of changing the address.
2. Install the applet on the Touch and configure `examples/screens.conf` with the helpers from `tests/ha/test_helpers.yaml`.
3. Execute the automated preflight with `HAQUADRANT_REPO_URL` and `HAQUADRANT_REQUIRE_PLUGIN=1`.
4. Perform the visual acceptance matrix in `README.md`, including non-English fitting and physical two-meter readability, and record actual results and remaining limitations here or in a repository issue. Do not mark Touch acceptance as passed until it has physically run.
5. After subsequent changes, run the local commands in `README.md` and keep `AGENTS.md` and this handoff synchronized. Preserve the unrelated `Squeezelite.app/`.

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
