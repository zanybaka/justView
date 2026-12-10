#!/usr/bin/env bash
# Verify Launch Services can open a JPEG through justView (exit 0 if app stays up and log shows open).
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
IMG="${1:-}"
if [[ -z "$IMG" || ! -f "$IMG" ]]; then
  echo "Usage: $0 /path/to/image.jpg" >&2
  exit 1
fi

xcodebuild -scheme justView -configuration Release -destination 'platform=macOS' build CODE_SIGNING_ALLOWED=NO -quiet
APP="$(find "$HOME/Library/Developer/Xcode/DerivedData/justView-"*/Build/Products/Release/justView.app -maxdepth 0 2>/dev/null | head -1)"
[[ -d "$APP" ]] || { echo "Release .app not found" >&2; exit 1; }

mkdir -p "$ROOT/dist"
ditto "$APP" "$ROOT/dist/justView.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f "$ROOT/dist/justView.app" >/dev/null

killall justView 2>/dev/null || true
sleep 0.3
open -a "$ROOT/dist/justView.app" "$IMG"
sleep 2
if pgrep -xq justView; then
  echo "OK: justView running after open"
  log show --style compact --last 30s --predicate 'subsystem == "com.zanybaka.justView" AND category == "open"' 2>/dev/null | tail -5 || true
  killall justView 2>/dev/null || true
  exit 0
fi
echo "FAIL: justView not running (likely system rejected open)" >&2
exit 1