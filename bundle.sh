#!/bin/sh
# Builds "ESPY.app" next to this script. With --install, also copies it to /Applications.
set -eu
cd "$(dirname "$0")"

# SWIFT_BUILD_FLAGS is for packagers, such as --disable-sandbox inside Homebrew's own sandbox.
# SIGN_IDENTITY names a Developer ID certificate; without it, the signature is a local one.
swift build -c release ${SWIFT_BUILD_FLAGS:-}
app="ESPY.app"
rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp Icon/AppIcon.icns Icon/AppIcon-*.png Scripts/read_flash.py "$app/Contents/Resources/"
cp .build/release/ESPy .build/release/espy-mcp "$app/Contents/MacOS/"
cat > "$app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key><string>ESPy</string>
    <key>CFBundleIconFile</key><string>AppIcon</string>
    <key>CFBundleIdentifier</key><string>io.github.max-power.espy</string>
    <key>CFBundleName</key><string>ESPY</string>
    <key>CFBundlePackageType</key><string>APPL</string>
    <key>CFBundleShortVersionString</key><string>0.2.5</string>
    <key>LSMinimumSystemVersion</key><string>14.0</string>
    <key>NSHighResolutionCapable</key><true/>
</dict>
</plist>
PLIST
identity="${SIGN_IDENTITY:--}"
# Notarization wants the hardened runtime and Apple's timestamp.
sign() {
    if [ "$identity" = - ]; then codesign --force --sign - "$1"
    else codesign --force --options runtime --timestamp --sign "$identity" "$1"; fi
}
sign "$app/Contents/MacOS/espy-mcp"
sign "$app"
echo "Built $PWD/$app"

if [ "${1:-}" = "--install" ]; then
    installed="/Applications/$app"
    if pgrep -if "$installed/Contents/MacOS/ESPy( |\$)" >/dev/null; then
        echo "Quit the installed ESPY first, then run this again." >&2
        exit 1
    fi
    # Only ever replace an earlier copy of this app.
    if [ -e "$installed" ]; then
        id=$(defaults read "$installed/Contents/Info" CFBundleIdentifier 2>/dev/null || true)
        case "$id" in
            io.github.max-power.espy | local.espy) ;; # local.espy was the ID up to 0.2.4
            *) echo "$installed is something else; not replacing it." >&2; exit 1 ;;
        esac
        rm -rf "$installed"
    fi
    ditto "$app" "$installed"
    echo "Installed $installed"
fi
