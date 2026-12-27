#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release -j "${SWIFT_JOBS:-2}"
BIN="$(swift build -c release --show-bin-path)/Infer"
APP="dist/Inferro.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
/usr/bin/ditto "$BIN" "$APP/Contents/MacOS/Infer"
cp LICENSE NOTICE "$APP/Contents/Resources/"
rm -rf "$APP/Contents/Resources/Icons" "$APP/Contents/Resources/Fonts" "$APP/Contents/Resources/Images"
/usr/bin/ditto "Sources/InferApp/Resources/Icons" "$APP/Contents/Resources/Icons"
if [ -d "Sources/InferApp/Resources/Fonts" ]; then
  /usr/bin/ditto "Sources/InferApp/Resources/Fonts" "$APP/Contents/Resources/Fonts"
fi
if [ -d "Sources/InferApp/Resources/Images" ]; then
  /usr/bin/ditto "Sources/InferApp/Resources/Images" "$APP/Contents/Resources/Images"
fi
if [ -f "Resources/Icons/Inferro.icns" ]; then
  cp "Resources/Icons/Inferro.icns" "$APP/Contents/Resources/Inferro.icns"
fi
cat > "$APP/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleName</key><string>Inferro</string>
<key>CFBundleDisplayName</key><string>Inferro</string>
<key>CFBundleIconFile</key><string>Inferro</string>
<key>CFBundleIdentifier</key><string>com.serebracode.infer</string>
<key>CFBundleExecutable</key><string>Infer</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>1.0.4</string>
<key>CFBundleVersion</key><string>5</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>LSUIElement</key><true/>
<key>ATSApplicationFontsPath</key><string>Fonts</string>
</dict></plist>
PLIST
/usr/bin/plutil -lint "$APP/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$APP"
/usr/bin/codesign --verify --deep --strict "$APP"
echo "Built $APP (local ad-hoc signing)"
