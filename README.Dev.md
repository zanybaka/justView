# justView — developer notes

- Xcode **26.x** (matches CI `macos-26`).
- Schemes: `justView`, `justView Benchmark` (no Sparkle, `JUSTVIEW_BENCHMARK` logging), `justViewTests`.
- Build unsigned: `CODE_SIGNING_ALLOWED=NO`.
- Deployment target: **macOS 15.0**, **arm64** only.
- Verify: `xcodebuild -scheme justView -destination 'platform=macOS' test CODE_SIGNING_ALLOWED=NO`
- Benchmark build logs `justView.didDisplay <ms>\t<path>` to stderr at first paint.
- **Cold TTFP (time to first paint):** `./scripts/benchmark-ttfp.sh` (updates `docs/benchmarks.md`).
- **TTFP harness env:** `JUSTVIEW_TTFP_MARKER=1` on Release binary is for scripts only (auto-quits after first paint).
- **Sparkle:** main `justView` links Sparkle 2.x; Benchmark does not. Generate EdDSA keys with Sparkle’s `generate_keys`, set `SUPublicEDKey` in `justView/Info.plist`, sign updates for `appcast.xml` before publishing.
- Until `SUPublicEDKey` is a real key, the app hides all update UI and never starts Sparkle.
- **RAW:** the first paint uses the embedded preview when it is at least as large as the window; otherwise the file is developed, which is slow. Full resolution always develops the file. Not tested against real camera files.
- Images with a side above 16384 px are drawn tiled. Files above 32768 px a side, or 512 MB decoded (about 134 MP), are refused.
- **Local release zip:** `./scripts/release-local.sh 0.1.0` → `dist/justView-0.1.0-macos-arm64.zip` (no upload).
- **Instruments:** not run in CI — manual checklist below.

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
