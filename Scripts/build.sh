#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
app="dist/My Islamic Library.app"
mkdir -p .build/modules "$app/Contents/MacOS" "$app/Contents/Resources"
swiftc -swift-version 5 -target arm64-apple-macosx13.0 -module-cache-path .build/modules \
    -O -whole-module-optimization Sources/*.swift -o .build/MyIslamicLibrary
cp .build/MyIslamicLibrary "$app/Contents/MacOS/.new"
mv "$app/Contents/MacOS/.new" "$app/Contents/MacOS/MyIslamicLibrary"
cp Resources/Info.plist "$app/Contents/"
cp Resources/AppIcon.icns "$app/Contents/Resources/"
codesign --force --sign - --entitlements Resources/Library.entitlements "$app"
codesign --verify --strict --verbose "$app"
file "$app/Contents/MacOS/MyIslamicLibrary"
ditto -c -k --keepParent "$app" "dist/My Islamic Library.zip"

