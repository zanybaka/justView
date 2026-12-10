#!/usr/bin/env bash
# Remove every justView.app on this machine for bundle id com.zanybaka.justView, then rebuild dist/.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"

killall justView 2>/dev/null || true
sleep 0.2

while IFS= read -r app; do
  [[ -d "$app" ]] || continue
  echo "Removing $app"
  rm -rf "$app"
done < <(mdfind 'kMDItemCFBundleIdentifier == "com.zanybaka.justView"' 2>/dev/null || true)

find "$HOME/Library/Developer/Xcode/DerivedData" -name 'justView.app' -type d 2>/dev/null | while IFS= read -r app; do
  echo "Removing $app"
  rm -rf "$app"
done

rm -rf "$ROOT/dist/justView.app"
echo "Done. Run ./scripts/smoke-open.sh /path/to/image.jpg to install a fresh dist/justView.app"