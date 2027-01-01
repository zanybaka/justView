#!/bin/bash
# Run in a logged-in macOS session. Keep all comparison products outside the checkout.
set -euo pipefail
cd "$(dirname "$0")/.."
work=${JV_CHECK_DIR:-$(mktemp -d /tmp/justView-check.XXXXXX)}
echo "Media check directory $work"
mkdir -p "$work/media"
work=$(cd "$work" && pwd)
cleanup() {
  local app reg=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
  for app in "$work"/{candidate,stable,pre}/Build/Products/Release/justView.app; do
    if [[ -d "$app" ]]; then "$reg" -u "$app" >/dev/null 2>&1 || true; fi
  done
  if [[ -z "${JV_CHECK_DIR:-}" && "$work" == /tmp/justView-check.?????? ]]; then
    rm -rf "$work"
  fi
}
if [[ -z "${JV_CHECK_DIR:-}" && -z "${1:-}" ]]; then trap cleanup EXIT; fi
build() {
  local name=$1 tree=$2
  (cd "$tree" && xcodebuild -scheme justView -configuration Release -destination 'platform=macOS' \
    -derivedDataPath "$work/$name" -onlyUsePackageVersionsFromResolvedFile build -quiet)
  if [[ "$name" != pre ]]; then
    xcrun swiftc -O -parse-as-library "$tree"/justView/Audio/*.swift \
      "$tree"/justView/Views/{MediaSlider,AirPlayButton}.swift scripts/audio-probe.swift -o "$work/$name-probe"
  fi
}
reference() {
  local source="$work/$1-tree"
  mkdir "$source"
  git archive "$2" | tar -xf - -C "$source"
  build "$1" "$source"
}
if [[ ${1:-} == --candidate ]]; then
  build candidate "$PWD"
  exit 0
elif [[ ${1:-} != --measure ]]; then
  reference pre 6eb6c5a43ff722002f6608de9da553d575c42431
  reference stable 3296c597aaaac5f44ca3f11b9f3a451fbafae667
  xcrun swiftc -parse-as-library justViewTests/VideoFixture.swift scripts/generate-media.swift -o "$work/media/generate"
  (cd "$work/media" && ./generate)
  build candidate "$PWD"
fi
if [[ ${1:-} == --prepare ]]; then exit 0; fi
bundle=Build/Products/Release/justView.app
# Recent bundles are subject to extra LaunchServices work. Give each the same minimum age.
python3 -c 'import os, sys, time
age = min(time.time() - os.stat(path).st_mtime for path in sys.argv[1:])
time.sleep(max(0, min(300, 301 - age)))' "$work"/{candidate,stable,pre}/"$bundle"
python3 scripts/benchmark-media.py "$work/candidate/$bundle" --baseline "$work/stable/$bundle" \
  --second-baseline "$work/pre/$bundle" --compare-video --trials "${JV_TRIALS:-18}" \
  --photo resources/benchmark-sample-24mp.jpg --photo resources/icon-source-1024.png \
  --video "$work/media/hd.mp4" --video "$work/media/4k.mov" --video "$work/media/sample.m4v"
python3 scripts/benchmark-audio.py "$work"
python3 scripts/check-launch-diagnostics.py --check-library "$work/candidate/$bundle" "$work/media/hd.mp4"
