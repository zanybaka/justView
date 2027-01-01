# justView — developer notes

- Xcode **26.x** (matches CI `macos-26`).
- Schemes: `justView`, `justView Benchmark` (no Sparkle, `JUSTVIEW_BENCHMARK` logging), `justViewTests`.
- Build unsigned: `CODE_SIGNING_ALLOWED=NO`.
- Deployment target: **macOS 15.0**, **arm64** only.
- Verify: `xcodebuild -scheme justView -destination 'platform=macOS' test CODE_SIGNING_ALLOWED=NO`
- Benchmark build logs `justView.didDisplay <ms>\t<path>` to stderr at first paint.
- **Cold TTFP (time to first paint):** `./scripts/benchmark-ttfp.sh` (updates `docs/benchmarks.md`).
- **TTFP harness env:** `JUSTVIEW_TTFP_MARKER=1` on Release binary is for scripts only. It quits after first paint. If the main loop is responsive after 2 seconds, a stalled run writes a diagnostic to stderr. The benchmark still fails at 10 seconds. An instance that has not painted exits after 12 seconds. Regular launches do not schedule these timers.
- **Sparkle:** main `justView` links Sparkle 2.x; Benchmark does not. Updates are verified with the EdDSA key in `SUPublicEDKey`; the private key stays in the maintainer’s keychain.
- Without a valid `SUPublicEDKey` the app hides all update UI and never starts Sparkle.
- **RAW:** the first paint uses the embedded preview when it is at least as large as the window; otherwise the file is developed, which is slow. Full resolution always develops the file. Not tested against real camera files.
- SVG and SVGZ files use AppKit’s native image representation for viewing and printing. The viewer draws the visible region at the current zoom. The limits are 32 MiB for both input and decompressed data and 32768 units per side. The raster byte limit does not apply to a vector canvas. SVG feature support depends on macOS.
- Raster images with a side above 16384 px are drawn tiled. Files above 32768 px a side, or 512 MB decoded (about 134 MP), are refused.
- **Release (GitHub Actions):** raise `MARKETING_VERSION` and `CURRENT_PROJECT_VERSION` (the build must be greater than the last `sparkle:version` in `appcast.xml`), commit and push to `main`, then push tag `v<version>`. `.github/workflows/release.yml` verifies the tag matches the project version, builds `dist/justView-<version>-macos-arm64.zip` with `./scripts/release-local.sh`, signs the zip with Sparkle’s `sign_update`, publishes GitHub release `v<version>`, and prepends the item to `appcast.xml` on `main` via `scripts/update-appcast.py`. Re-running the workflow for the same tag is safe.
- **Signing secret:** export the Sparkle EdDSA private key (`generate_keys -x <file>`) and add the exported file contents as repository secret `SPARKLE_PRIVATE_KEY` (Settings → Secrets and variables → Actions). The private key is never committed; `SUPublicEDKey` in `Info.plist` remains public.
- **Manual release fallback:** bump the versions, `./scripts/release-local.sh <version>`, sign the zip with `sign_update`, `gh release create v<version> dist/justView-<version>-macos-arm64.zip`, then `python3 scripts/update-appcast.py --appcast appcast.xml --version <version> --build <build> --url <release-zip-url> --signature <edSignature> --length <bytes>`.
- **Instruments:** not run in CI — manual checklist below.

## Audio regression

See [audio checks](docs/audio.md) for the pre-audio reference, fixtures and launch measurements. Use the same tag for photos and movies. The audio tests generate silent files locally.

## Video and photo regression

See [design and checks](docs/video.md) and [tasks](BACKLOG.md). Run XCTest first.
For photo comparisons use the latest published release from GitHub. Verify the
asset digest and extract the original app. The v0.1.1 build supports photos.
Use the previous video-capable Release as a separate movie reference. Set
BASE, VIDEO_BASE and NEW to those three justView.app paths.

```bash
samples=$(mktemp -d)
xcrun swiftc justViewTests/VideoFixture.swift scripts/generate-media.swift -o "$samples/generate"
(cd "$samples" && ./generate)
python3 scripts/benchmark-media.py "$NEW" --baseline "$BASE" --video-baseline "$VIDEO_BASE" \
  --photo resources/benchmark-sample-24mp.jpg --photo resources/icon-source-1024.png \
  --video "$samples/hd.mp4" --video "$samples/4k.mov" --video "$samples/sample.m4v"
```

When the published release supports both types, replace `--video-baseline "$VIDEO_BASE"`
with `--compare-video` to use the same release for all comparisons.

Compare bundles of similar age. On this Mac the delay before process creation
was higher for roughly five minutes after the .app directory changed. Preserve
bundle timestamps when copying with `ditto`. Repeat the run once both builds
have settled. The script prints the bundle ages, the external total and separate
medians inside and outside the app timer. Use `--photo resources/icon-source-1024.png`
for a second photo sample.

The runner launches new instances in the background. Use valid local clips only.
The Release marker exits the test instance on first frame. If a clip cannot play,
the runner times out and the error window must be closed. The synthetic clips
have no audio. Use a disposable folder for manual Trash checks.

## Instruments checklist (pre-release)

Run manually before shipping; CI runs unit tests only.

| Check | How | Pass | Fail | Notes |
|-------|-----|------|------|-------|
| Time Profiler | Cold `open -a dist/justView.app sample.jpg`; main thread idle during decode | ☐ | ☐ | Decode on `LoadScheduler` queues |
| Allocations | Folder of 20–50 images, Settings → Prefetch **Extended**, browse all | ☐ | ☐ | RSS vs ~2048 MiB budget |
| Leaks | Same session, 5 min navigation | ☐ | ☐ | No growth after cache warm |

Log results in `docs/benchmarks.md` (committed template; fill timings locally).

## App icon

Source: `resources/icon-source-1024.png`. The sizes in `justView/Assets.xcassets/AppIcon.appiconset` are generated from it.

Marketing screenshot: regenerate empty-window still with `node scripts/render-marketing-empty-window.mjs` (README PNG 2240×1400; then crop window to `pohub-site/src/assets/projects/justview.webp` 440×275 — see script header).
