# Lyrion plugin best practices for HAQuadrant

## Primary references

- [Lyrion: Music Service Plugin Implementation Guide](https://lyrion.org/reference/music-service-plugin/) — module layout, asynchronous server requests versus synchronous scanner/importer requests, caching, rate limits and localization.
- [LMS `DEVELOPERS.md`](https://raw.githubusercontent.com/LMS-Community/slimserver/HEAD/DEVELOPERS.md) — HTTP methods and asynchronous request options.
- [`Slim/Networking/SimpleAsyncHTTP.pm`](https://raw.githubusercontent.com/LMS-Community/slimserver/HEAD/Slim/Networking/SimpleAsyncHTTP.pm) — non-blocking HTTP, callbacks, caching, timeouts and TLS options. LMS is single-threaded, so a blocking request can stall the server.
- [Lyrion: Repository File Reference](https://lyrion.org/reference/repository-dev/) — versioned ZIP filenames, SHA-1 values and repository XML.
- [Lyrion: Adding translations](https://lyrion.org/contributing/adding-translations/) — tab-separated `strings.txt` entries and an English fallback for every token.
- [Lyrion: SqueezePlay applet development](https://lyrion.org/reference/squeezeplay-applet/) and the [`SetupSqueezeboxApplet.lua` example](https://raw.githubusercontent.com/LMS-Community/slimserver/HEAD/SetupSqueezeboxApplet.lua) — applet text uses `self:string("TOKEN")`, with optional formatting arguments.
- [LMS development containers](https://raw.githubusercontent.com/LMS-Community/slimserver/HEAD/DEVCONTAINERS.md) — a reproducible LMS development environment when local module shims are not enough.

The music-service guide also contains scanner and importer advice. HAQuadrant is a state-display plugin, so that advice does not justify an architecture rewrite.

## Practices already present

- Server requests use `Slim::Networking::SimpleAsyncHTTP`, with `cache => 0` and a five-second timeout. Entity IDs are deduplicated before fetching, and the applet polls once per 60 seconds.
- Home Assistant states and attributes are treated as untrusted input. Missing, unknown, unavailable and malformed values use the documented fallback instead of crashing the plugin or applet.
- Server diagnostics use the `plugin.haquadrant` logging category.
- `install.xml`, `strings.txt`, versioned plugin packages, a flat applet ZIP and SHA-1 repository metadata are generated and checked by the repository tests.
- `t/02-plugin-load.t` loads the real `Plugin.pm` with minimal LMS shims. This catches import and initialization errors that a standalone syntax check cannot reliably check without LMS installed.

## Localization change in 1.2.2

The Wattson configuration fallback and the screen-rotation footer no longer contain hard-coded English UI text. They use `self:string` tokens with formatting arguments. Their English fallback text is unchanged.

`tests/test_repository.py` checks the English fallback values, the footer call and that the applet's localization tokens have definitions in `strings.txt`. Other translations still need review and physical fitting on the Touch; repository metadata remains English (`lang="EN"`).

## Checklist for future changes

1. Use asynchronous HTTP for normal LMS server requests. Reserve synchronous requests for scanner/importer code where the LMS guidance permits them.
2. Avoid unnecessary requests: deduplicate entity IDs, use appropriate short-lived caching and respect remote rate limits.
3. Validate configuration and remote data at the boundary. Preserve the existing fallback behavior for bad or missing values.
4. Put user-visible text in `strings.txt` with an `EN` fallback. Use `self:string` in applets and the LMS string API in server UI code; do not use `jnt` for translation.
5. Run the Perl, Lua and Python tests, rebuild with `scripts/build.sh`, and inspect the actual ZIP contents and hashes. Keep `HAQuadrantUtil.lua` free of Jive imports and compatible with the old SqueezePlay Lua environment.
6. Use `plugin.haquadrant` logs to separate fetch/authentication failures from rendering failures. Rendering, rotation, tap handling, restart recovery and two-meter readability still require a physical Touch check.

## Remaining verification

- Load the release in the real LMS and verify Supervisor authentication and asynchronous callbacks.
- Install the applet on the Touch and run the visual and interaction acceptance matrix.
- Review non-English translations and their physical fit.
- Run `tests/test_util.lua` in an environment with a Lua interpreter; none is installed in the current development environment.
