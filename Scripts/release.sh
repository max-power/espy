#!/bin/sh
# Builds the signed, notarized download for a GitHub release and writes the Homebrew cask for it, both in dist/.
# It sends the app to Apple's notary service; it publishes nothing.
#
# Needs a "Developer ID Application" certificate in the keychain and a saved notarization login:
#   xcrun notarytool store-credentials espy
#
# SIGN_IDENTITY picks a certificate if there are several, NOTARY_PROFILE another saved login.
set -eu
cd "$(dirname "$0")/.."
profile="${NOTARY_PROFILE:-espy}"
# The download is for Apple silicon only, and the build is for the Mac it runs on.
[ "$(uname -m)" = arm64 ] || { echo "Build the release on an Apple silicon Mac." >&2; exit 1; }

identity="${SIGN_IDENTITY:-}"
if [ -z "$identity" ]; then
    found=$(security find-identity -v -p codesigning | sed -n 's/.*"\(Developer ID Application:[^"]*\)".*/\1/p' | sort -u)
    [ -n "$found" ] || { echo "There is no Developer ID Application certificate in the keychain." >&2; exit 1; }
    [ "$(echo "$found" | wc -l)" -eq 1 ] || { printf 'Set SIGN_IDENTITY to one of:\n%s\n' "$found" >&2; exit 1; }
    identity=$found
fi
xcrun notarytool history --keychain-profile "$profile" >/dev/null 2>&1 || {
    echo "Apple does not accept the saved login \"$profile\". Run: xcrun notarytool store-credentials $profile" >&2
    exit 1
}

SIGN_IDENTITY="$identity" ./bundle.sh
version=$(plutil -extract CFBundleShortVersionString raw ESPY.app/Contents/Info.plist)
zip="dist/ESPY-$version.zip"
mkdir -p dist
rm -f "$zip"
ditto -c -k --keepParent ESPY.app "$zip"
xcrun notarytool submit "$zip" --keychain-profile "$profile" --wait
# Stapling fails unless Apple accepted the app.
xcrun stapler staple ESPY.app || {
    echo "Not notarized. For the reasons: xcrun notarytool log <id above> --keychain-profile $profile" >&2
    rm -f "$zip"
    exit 1
}
spctl --assess --type execute --verbose ESPY.app
# Zip again, now with the ticket inside.
rm -f "$zip"
ditto -c -k --keepParent ESPY.app "$zip"

sha=$(shasum -a 256 "$zip" | cut -d ' ' -f 1)
sed -e "s/@VERSION@/$version/" -e "s/@SHA256@/$sha/" Scripts/cask.rb.in > dist/espy.rb

cat <<DONE

Ready: $zip and dist/espy.rb

To publish, once this version's commit is pushed:
  1. gh release create v$version "$zip" --title "ESPY $version" --generate-notes
  2. Copy dist/espy.rb to Casks/espy.rb in max-power/homebrew-tap, commit and push
DONE
