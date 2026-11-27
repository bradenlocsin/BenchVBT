#!/usr/bin/env bash
# Copies the debug dumps (Documents/Debug/set-*) off the watch into ./debug-dumps/.
#   ./pull-debug.sh            # uses the watch found by refresh.sh
#   WATCH_ID=... ./pull-debug.sh
set -euo pipefail
cd "$(dirname "$0")"

if [[ "$(xcode-select -p 2>/dev/null)" == *CommandLineTools* && -z "${DEVELOPER_DIR:-}" ]]; then
  XCODE_APP="$(ls -d /Applications/Xcode*.app 2>/dev/null | sort -V | tail -1 || true)"
  [[ -n "$XCODE_APP" ]] && export DEVELOPER_DIR="$XCODE_APP/Contents/Developer"
fi

DEVICE="${WATCH_ID:-$(cat .watch-device 2>/dev/null || true)}"
[[ -n "$DEVICE" ]] || { echo "No device: run ./refresh.sh once or set WATCH_ID" >&2; exit 1; }
BUNDLE_ID="$(sed -n 's/^BENCHVBT_BUNDLE_ID *= *//p' Config/Local.xcconfig).watchkitapp"

DEST="debug-dumps/$(date +%Y%m%d-%H%M%S)"
mkdir -p "$DEST"
echo "Copying Documents/Debug from $BUNDLE_ID on $DEVICE → $DEST"
xcrun devicectl device copy from \
  --device "$DEVICE" \
  --domain-type appDataContainer --domain-identifier "$BUNDLE_ID" \
  --source Documents/Debug --destination "$DEST"

echo
find "$DEST" -name 'reps.csv' | sort | while read -r f; do
  echo "── $(basename "$(dirname "$f")")"
  column -s, -t < "$f"
done
