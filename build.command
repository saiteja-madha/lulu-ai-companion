#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if ! xcode-select -p >/dev/null 2>&1; then echo 'Install Command Line Tools: xcode-select --install'; exit 1; fi
TMPDIR_BUILD=$(mktemp -d)
trap 'rm -rf "$TMPDIR_BUILD"' EXIT
xcrun swiftc -swift-version 5 -O -target "$(uname -m)-apple-macos13.0" -framework AppKit -framework SwiftUI -framework ApplicationServices -framework Security -framework ServiceManagement -framework UserNotifications -framework Network -framework CryptoKit -lsqlite3 Sources/*.swift -o "$TMPDIR_BUILD/companion"
APP="$PWD/LuLu AI Companion.app"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp AppIcon.icns "$APP/Contents/Resources/AppIcon.icns"
mv "$TMPDIR_BUILD/companion" "$APP/Contents/MacOS/LuLuAICompanion"
codesign --force --sign "${LULU_SIGNING_IDENTITY:--}" "$APP"
codesign --verify --strict "$APP"
bundle_id=$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$APP/Contents/Info.plist")
/usr/bin/tccutil reset Accessibility "$bundle_id"
echo "Built: $APP"
open "$APP"
