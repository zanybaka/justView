# justView benchmarks

Cold open on **24 MP sample** (`resources/benchmark-sample-24mp.jpg`, 6000×4000, generated once via `scripts/benchmark-ttfp.sh`).

| App | Config | TTFP median (cold) | Neighbor (cached) | Notes |
|-----|--------|--------------------|----------------------|-------|
| justView Benchmark | 24 MP JPEG | **284 ms** | TBD | `justView.didDisplay` — first paint |
| justView Release | 24 MP JPEG | **294 ms** | TBD | Sparkle linked; `JUSTVIEW_TTFP_MARKER=1` |

**Last run:** 2026-12-09, **Apple M1 Pro**, 5 trials each, `killall` + 0.6 s between trials (no `purge`). Command: `./scripts/benchmark-ttfp.sh`.

The time is counted from the start of the justView process to its first decoded frame, so it excludes the time macOS takes to launch the app. The sample is a synthetic, highly compressible JPEG; real photos and other hardware will differ.

## How to reproduce

```bash
./scripts/benchmark-ttfp.sh
# optional: BENCH_TRIALS=10 ./scripts/benchmark-ttfp.sh
```

Benchmark target also supports CLI open: `justView Benchmark.app/Contents/MacOS/justView Benchmark /path/to.jpg`.

## Regression guards (CI)

`justViewTests` / `ImageDecoderRegressionTests` (DEBUG):

- `decodeDisplay` / `decodeFull` each perform **one** `CGImageSourceCreateWithURL` (open-count hook).
- Embedded `sourcePixelWidth` avoids extra `metadata()` on the full-upgrade hot path.
- Wall-clock budget smoke on 512² PNG (not a substitute for cold-start table above).

See [video regression results](video.md) for the separate LaunchServices comparison.
