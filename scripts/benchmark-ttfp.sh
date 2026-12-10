#!/usr/bin/env bash
# Cold TTFP: time from process start to the first decoded frame on a fixed sample.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
SAMPLE="${1:-$ROOT/resources/benchmark-sample-24mp.jpg}"
TRIALS="${BENCH_TRIALS:-5}"
WARMUP_KILL_SLEEP=0.6

usage() {
  echo "Usage: $0 [sample.jpg]" >&2
  echo "Env: BENCH_TRIALS=5" >&2
  exit 1
}

ensure_sample() {
  if [[ -f "$SAMPLE" ]]; then
    return
  fi
  echo "Generating 24 MP benchmark JPEG (6000×4000)…" >&2
  mkdir -p "$(dirname "$SAMPLE")"
  local tmp_png="${TMPDIR:-/tmp}/jv-bench-24mp.png"
  local src="$ROOT/resources/icon-source-1024.png"
  if [[ ! -f "$src" ]]; then
    echo "Missing $src" >&2
    exit 1
  fi
  sips -z 4000 6000 "$src" --out "$tmp_png" >/dev/null
  sips -s format jpeg -s formatOptions 85 "$tmp_png" --out "$SAMPLE" >/dev/null
  echo "Wrote $SAMPLE ($(du -h "$SAMPLE" | awk '{print $1}'))" >&2
}

bench_emit() {
  local label="$1" med="$2"
  shift 2
  echo "__BENCH__|${label}|${med}|$*"
}

median_of() {
  python3 - "$@" <<'PY'
import sys
vals = sorted(float(x) for x in sys.argv[1:] if x)
if not vals:
    print("nan")
    sys.exit(1)
m = len(vals) // 2
print(f"{vals[m]:.0f}" if len(vals) % 2 else f"{(vals[m-1]+vals[m])/2:.0f}")
PY
}

kill_app() {
  local name="$1"
  killall "$name" 2>/dev/null || true
  sleep "$WARMUP_KILL_SLEEP"
}

measure_justview_binary() {
  local app="$1"
  local label="$2"
  local exe_name bin
  exe_name="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleExecutable' "$app/Contents/Info.plist" 2>/dev/null || true)"
  if [[ -z "$exe_name" ]]; then
    echo "skip $label (no CFBundleExecutable)" >&2
    return
  fi
  bin="$app/Contents/MacOS/$exe_name"
  if [[ ! -x "$bin" ]]; then
    echo "skip $label (missing $bin)" >&2
    return
  fi
  local results=()
  local i
  for ((i = 1; i <= TRIALS; i++)); do
    kill_app "$exe_name"
    local err log
    err="$(mktemp)"
    log="$(mktemp)"
    if [[ "$label" == "justView Release" ]]; then
      JUSTVIEW_TTFP_MARKER=1 "$bin" "$SAMPLE" 2>"$err" >"$log" &
    else
      "$bin" "$SAMPLE" 2>"$err" >"$log" &
    fi
    local pid=$!
  local deadline=$((SECONDS + 120))
    local ms=""
    while (( SECONDS < deadline )); do
      if grep -q $'^justView\.didDisplay ' "$err" 2>/dev/null; then
        ms="$(grep $'^justView\.didDisplay ' "$err" | head -1 | awk '{print $2}')"
        break
      fi
      if ! kill -0 "$pid" 2>/dev/null; then
        break
      fi
      sleep 0.02
    done
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    rm -f "$log"
    rm -f "$err"
    if [[ -n "$ms" ]]; then
      results+=("$ms")
      echo "  trial $i: ${ms} ms ($label)" >&2
    else
      echo "  trial $i: TIMEOUT ($label)" >&2
    fi
  done
  if [[ ${#results[@]} -eq 0 ]]; then
    bench_emit "$label" "NA"
    return
  fi
  local med
  med="$(median_of "${results[@]}")"
  bench_emit "$label" "$med" "${results[@]}"
}

[[ "${1:-}" == "-h" || "${1:-}" == "--help" ]] && usage
ensure_sample

echo "Sample: $SAMPLE ($(sips -g pixelWidth -g pixelHeight "$SAMPLE" 2>/dev/null | awk '/pixel/ {printf "%s ", $2} END {print ""}')" >&2
echo "Trials per app: $TRIALS (kill + ${WARMUP_KILL_SLEEP}s between)" >&2

echo "Building justView Benchmark…" >&2
xcodebuild -scheme 'justView Benchmark' -destination 'platform=macOS' build CODE_SIGNING_ALLOWED=NO -quiet

BENCH_APP="$(find "$HOME/Library/Developer/Xcode/DerivedData" -path '*/Build/Products/Debug/justView Benchmark.app' 2>/dev/null | head -1)"
if [[ -z "$BENCH_APP" ]]; then
  BENCH_APP="$(find "$HOME/Library/Developer/Xcode/DerivedData" -path '*/Build/Products/Release/justView Benchmark.app' 2>/dev/null | head -1)"
fi
RELEASE_APP="$ROOT/dist/justView.app"

OUT="$(mktemp)"
{
  measure_justview_binary "$BENCH_APP" "justView Benchmark"
  if [[ -d "$RELEASE_APP" ]]; then
    measure_justview_binary "$RELEASE_APP" "justView Release"
  fi
} | tee "$OUT" >&2

HOST="$(sysctl -n machdep.cpu.brand_string 2>/dev/null || echo "Apple Silicon")"
DATE="$(date -u +"%Y-%m-%dT%H:%M:%SZ")"

ROOT="$ROOT" python3 - "$OUT" "$HOST" "$DATE" "$SAMPLE" <<'PY'
import os, pathlib, sys
out_path, host, date, sample = sys.argv[1:5]
root = pathlib.Path(os.environ["ROOT"])
rows: dict[str, str] = {}
for line in pathlib.Path(out_path).read_text().splitlines():
    if not line.startswith("__BENCH__|"):
        continue
    parts = line.split("|", 3)
    if len(parts) < 3:
        continue
    label, med = parts[1], parts[2]
    rows[label] = "NA" if med == "NA" else f"{med} ms"
md = root / "docs" / "benchmarks.md"
table_keys = {
    "justView Benchmark": "justView Benchmark",
    "justView Release": "justView Release",
}
lines_out = []
for raw in md.read_text().splitlines():
    if raw.startswith("| ") and not raw.startswith("| App"):
        cells = [c.strip() for c in raw.strip("|").split("|")]
        if cells and cells[0] in table_keys:
            label = table_keys[cells[0]]
            if label in rows:
                while len(cells) < 5:
                    cells.append("")
                cells[2] = rows[label] if rows[label] != "NA" else "NA"
                cells[4] = f"auto {date}"
                raw = "| " + " | ".join(cells) + " |"
    lines_out.append(raw)
md.write_text("\n".join(lines_out) + "\n")
print(f"Updated {md} ({len(rows)} apps)")
PY

rm -f "$OUT"
echo "Done. See docs/benchmarks.md" >&2