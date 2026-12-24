#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."

APP="dist/Inferro.app"
DMG="dist/Inferro.dmg"
ICNS="Resources/Icons/Inferro.icns"
VOL_NAME="Inferro"

if [ ! -d "$APP" ]; then
  echo "Missing $APP — run ./scripts/build-app.sh first." >&2
  exit 1
fi

STAGE="$(mktemp -d /tmp/inferro-dmg-stage.XXXXXX)"
RW_DMG="$(mktemp -u /tmp/inferro-rw.XXXXXX).dmg"
MOUNT_DIR=""

cleanup() {
  if [ -n "$MOUNT_DIR" ] && [ -d "$MOUNT_DIR" ]; then
    /usr/bin/hdiutil detach "$MOUNT_DIR" -quiet || /usr/bin/hdiutil detach "$MOUNT_DIR" -force -quiet || true
  fi
  rm -rf "$STAGE" "$RW_DMG"
}
trap cleanup EXIT

/usr/bin/ditto "$APP" "$STAGE/Inferro.app"
ln -s /Applications "$STAGE/Applications"
if [ -f "$ICNS" ]; then
  cp "$ICNS" "$STAGE/.VolumeIcon.icns"
fi

rm -f "$DMG"

# Create a temporary read-write HFS+ DMG so we can set the custom volume icon bit cleanly.
/usr/bin/hdiutil create \
  -srcfolder "$STAGE" \
  -volname "$VOL_NAME" \
  -fs HFS+ \
  -format UDRW \
  -ov \
  "$RW_DMG" >/dev/null

if [ -f "$ICNS" ] && [ -x /usr/bin/SetFile ]; then
  MOUNT_DIR="$(mktemp -d /tmp/inferro-mount.XXXXXX)"
  /usr/bin/hdiutil attach "$RW_DMG" -mountpoint "$MOUNT_DIR" -nobrowse -quiet
  /usr/bin/SetFile -a C "$MOUNT_DIR"
  /usr/bin/hdiutil detach "$MOUNT_DIR" -quiet
  rmdir "$MOUNT_DIR" 2>/dev/null || true
  MOUNT_DIR=""
fi

/usr/bin/hdiutil convert "$RW_DMG" -format UDZO -imagekey zlib-level=9 -o "$DMG" >/dev/null
/usr/bin/hdiutil verify "$DMG" >/dev/null

echo "Built $DMG ($(du -h "$DMG" | awk '{print $1}'))"
