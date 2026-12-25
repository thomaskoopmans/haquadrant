# Lyrion plugin best practices for HAQuadrant

## Primary references

- [Lyrion: Music Service Plugin Implementation Guide](https://lyrion.org/reference/music-service-plugin/) — module layout, asynchronous server requests versus synchronous scanner/importer requests, caching, rate limits and localization.
- [LMS `DEVELOPERS.md`](https://raw.githubusercontent.com/LMS-Community/slimserver/HEAD/DEVELOPERS.md) — HTTP methods and asynchronous request options.
- [`Slim/Networking/SimpleAsyncHTTP.pm`](https://raw.githubusercontent.com/LMS-Community/slimserver/HEAD/Slim/Networking/SimpleAsyncHTTP.pm) — non-blocking HTTP, callbacks, caching, timeouts and TLS options. LMS is single-threaded, so a blocking request can stall the server.
- [Lyrion: Repository File Reference](https://lyrion.org/reference/repository-dev/) — versioned ZIP filenames, SHA-1 values and repository XML. It warns that unversioned archive names can reuse cached downloads and break upgrades.
- [GitHub: Linking to releases](https://docs.github.com/en/repositories/releasing-projects-on-github/linking-to-releases) — `/releases/latest/download/asset-name` provides a stable link to an asset on the latest release.
- [Lyrion: Adding translations](https://lyrion.org/contributing/adding-translations/) — tab-separated `strings.txt` entries and an English fallback for every token.
- [Lyrion: SqueezePlay applet development](https://lyrion.org/reference/squeezeplay-applet/) and the [`SetupSqueezeboxApplet.lua` example](https://raw.githubusercontent.com/LMS-Community/slimserver/HEAD/SetupSqueezeboxApplet.lua) — applet text uses `self:string("TOKEN")`, with optional formatting arguments.
- Bundled SqueezePlay 9.0.0r1607 `Surface.lua`, `locale.lua` and existing applets — the old Lua sandbox requires explicit local global captures, `filledRectangle` uses inclusive `x1, y1, x2, y2` coordinates, and a no-argument locale lookup can return a table with a `__tostring` metamethod rather than a Lua string.
- [LMS development containers](https://raw.githubusercontent.com/LMS-Community/slimserver/HEAD/DEVCONTAINERS.md) — a reproducible LMS development environment when local module shims are not enough.

The music-service guide also contains scanner and importer advice. HAQuadrant is a state-display plugin, so that advice does not justify an architecture rewrite.

## Practices already present

- Server requests use `Slim::Networking::SimpleAsyncHTTP`, with `cache => 0` and a five-second timeout. Entity IDs are deduplicated before fetching, and the applet polls once per 60 seconds.
- Home Assistant states and attributes are treated as untrusted input. Missing, unknown, unavailable and malformed values use the documented fallback instead of crashing the plugin or applet.
- Server diagnostics use the `plugin.haquadrant` logging category.
- `install.xml`, `strings.txt`, versioned plugin packages, a flat applet ZIP and SHA-1 repository metadata are generated and checked by the repository tests.
- `t/02-plugin-load.t` loads the real `Plugin.pm` with minimal LMS shims. This catches import and initialization errors that a standalone syntax check cannot reliably check without LMS installed.

## Stable repository URL

LMS uses this project repository address once:

```text
https://github.com/thomaskoopmans/haquadrant/releases/latest/download/repo.xml
```

The versioned `HAQUADRANT_REPO_BASE_URL` used during a build is only the base for the ZIP links inside that release's XML. The renderer prints the stable LMS URL when it recognizes a GitHub Releases base URL. Each new release must still upload `repo.xml` and both versioned ZIPs. The stable URL then selects the new XML without changing the LMS repository setting, while the XML continues to reference immutable versioned ZIP filenames and their SHA-1 values.

Do not replace the ZIP filenames or their URLs with unversioned `latest` downloads: that would conflict with Lyrion's cache warning. The stable URL is for the repository XML only. `tests/test_repository.py` covers version-independent stable URL generation, versioned artifact links and preflight reading through the stable repository address.

## Localization change in 1.2.2

The Wattson configuration fallback and the screen-rotation footer no longer contain hard-coded English UI text. They use `self:string` tokens with formatting arguments. Their English fallback text is unchanged.

`tests/test_repository.py` checks the English fallback values, the footer call and that the applet's localization tokens have definitions in `strings.txt`. Other translations still need review and physical fitting on the Touch; repository metadata remains English (`lang="EN"`).

## SqueezePlay compatibility findings — 2026-12-25

A native arm64 SqueezePlay emulator reproduced three independent applet defects before the fix:

1. `type` and `tonumber` were used without explicit local captures in the old sandbox. `HAQuadrantUtil.lua` also needed explicit `math`, `tonumber`, `tostring` and `type` imports/captures.
2. A no-argument `self:string(...)` result reached `Surface:drawText` as a locale table. `_drawFitted` now applies `tostring` before calling the C text API.
3. Several rectangles passed width and height to `filledRectangle`, although SqueezePlay expects inclusive end coordinates. Wrongly sized Wattson and Energy rectangles painted over values and labels. All applet rectangles now use the pure `Util.fillRect` helper; its nonzero-origin and one-pixel cases are covered in `tests/test_util.lua`.

The emulator visually verified clock, quadrants, Wattson, Energy and the empty-Wattson fallback, including a final run using the exact files from the built flat ZIP. It also exercised real Comet JSON callbacks against an isolated synthetic localhost service, out-of-order responses, malformed-data fallback, recovery, rotation, mouse-press close, warm reopen, cold process restart and screensaver registration. These are emulator results, not physical Touch or real LMS acceptance. `tests/test_repository.py` adds source-contract checks for the sandbox globals, text normalization and central rectangle helper; those static checks supplement rather than replace the emulator and Lua behavioral tests.

## Checklist for future changes

1. Use asynchronous HTTP for normal LMS server requests. Reserve synchronous requests for scanner/importer code where the LMS guidance permits them.
2. Avoid unnecessary requests: deduplicate entity IDs, use appropriate short-lived caching and respect remote rate limits.
3. Validate configuration and remote data at the boundary. Preserve the existing fallback behavior for bad or missing values.
4. Put user-visible text in `strings.txt` with an `EN` fallback. Use `self:string` in applets and the LMS string API in server UI code; do not use `jnt` for translation.
5. Run the Perl, Lua and Python tests, rebuild with `scripts/build.sh`, and inspect the actual ZIP contents and hashes. Keep `HAQuadrantUtil.lua` free of Jive imports and compatible with the old SqueezePlay Lua environment. Capture sandbox globals explicitly, normalize locale values before C text APIs and route rectangles through `Util.fillRect`.
6. Use `plugin.haquadrant` logs to separate fetch/authentication failures from rendering failures. Emulator rendering and interaction checks are useful regression evidence, but font fitting, non-English text, rotation, tap handling, restart recovery and two-meter readability still require a physical Touch check.

## Remaining verification

- Load the release in the real LMS, refresh the stable `releases/latest/download/repo.xml` repository after a subsequent release and verify Supervisor authentication and asynchronous callbacks.
- Install the applet on the Touch and run the visual and interaction acceptance matrix.
- Review non-English translations and their physical fit.
- Visually verify other repository target sizes before claiming support. Emulator acceptance covered 480×272 only; Energy tile text offsets are fixed for that geometry.
- Run `tests/test_util.lua` in each new development environment. The current Mac has no system Lua; this change was tested with a temporary Lua 5.1.5 interpreter under `/tmp`, not a system-wide installation.
