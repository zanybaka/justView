#!/usr/bin/env bash
# Local ad-hoc signed release zip (no GitHub upload). Usage: ./scripts/release-local.sh [version]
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
BUILD="$ROOT/dist/build"
rm -rf "$BUILD" "$ROOT/dist/justView.app" "$ARCHIVE"
# Ad-hoc signed (CODE_SIGN_IDENTITY "-" from the project): the bundle seal must be valid.
xcodebuild -scheme justView -configuration Release -destination 'platform=macOS' -derivedDataPath "$BUILD" build -quiet
APP="$BUILD/Build/Products/Release/justView.app"
if [[ ! -d "$APP" ]]; then
  echo "Release .app not found" >&2
  exit 1
fi
ditto "$APP" "$ROOT/dist/justView.app"
codesign --verify --deep --strict "$ROOT/dist/justView.app"
LSREGISTER="/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister"
"$LSREGISTER" -f "$ROOT/dist/justView.app" >/dev/null
ditto -c -k --keepParent "$ROOT/dist/justView.app" "$ARCHIVE"
echo "Wrote $ARCHIVE ($(du -h "$ARCHIVE" | awk '{print $1}'))"
echo "Installed: $ROOT/dist/justView.app (Launch Services updated)"