#!/usr/bin/env bash
# Local unsigned release zip (no GitHub upload). Usage: ./scripts/release-local.sh [version]
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
INFO_PLIST="$ROOT/justView/Info.plist"
if [[ -f "$INFO_PLIST" ]] && grep -q 'REPLACE_WITH_EDDSA' "$INFO_PLIST"; then
  echo "Sparkle SUPublicEDKey is still a placeholder in justView/Info.plist — set a real key before release." >&2
  exit 1
fi
VER="${1:-0.1.0}"
ARCHIVE="$ROOT/dist/justView-${VER}-macos-arm64.zip"
mkdir -p "$ROOT/dist"
cd "$ROOT"
xcodebuild -scheme justView -configuration Release -destination 'platform=macOS' build CODE_SIGNING_ALLOWED=NO -quiet
APP="$(find "$HOME/Library/Developer/Xcode/DerivedData" -path '*/Build/Products/Release/justView.app' | head -1)"
if [[ ! -d "$APP" ]]; then
  echo "Release .app not found" >&2
  exit 1
fi
ditto "$APP" "$ROOT/dist/justView.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f "$ROOT/dist/justView.app" >/dev/null
ditto -c -k --keepParent "$ROOT/dist/justView.app" "$ARCHIVE"
echo "Wrote $ARCHIVE ($(du -h "$ARCHIVE" | awk '{print $1}'))"
echo "Installed: $ROOT/dist/justView.app (Launch Services updated)"