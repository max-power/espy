#!/bin/sh
# Builds "ESPy.app" next to this script. With --install, also copies it to /Applications.
set -eu
cd "$(dirname "$0")"

# SWIFT_BUILD_FLAGS is for packagers, such as --disable-sandbox inside Homebrew's own sandbox.
swift build -c release ${SWIFT_BUILD_FLAGS:-}
app="ESPy.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Icon/AppIcon.icns Scripts/read_flash.py "$app/Contents/Resources/"
cp .build/release/ESPy .build/release/espy-mcp "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>ESPy</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>local.espy</string>
    <key>CFBundleName</key><string>ESPy</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.2.1</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
codesign --force --sign - "$app/Contents/MacOS/espy-mcp"
codesign --force --sign - "$app"
# After signing: the custom icon adds a file that codesign would reject.
swift Icon/set-icon.swift "$app"
echo "Built $PWD/$app"

if [ "${1:-}" = "--install" ]; then
    installed="/Applications/$app"
    if pgrep -f "$installed/Contents/MacOS/ESPy( |\$)" >/dev/null; then
        echo "Quit the installed ESPy first, then run this again." >&2
        exit 1
    fi
    # Only ever replace an earlier copy of this app.
    if [ -e "$installed" ]; then
        id=$(defaults read "$installed/Contents/Info" CFBundleIdentifier 2>/dev/null || true)
        [ "$id" = local.espy ] || { echo "$installed is something else; not replacing it." >&2; exit 1; }
        rm -rf "$installed"
    fi
    ditto "$app" "$installed"
    echo "Installed $installed"
fi
