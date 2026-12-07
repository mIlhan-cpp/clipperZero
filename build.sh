#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p build/module-cache
# Sign outside cloud-managed folders, which can add Finder metadata during signing.
stage=$(mktemp -d)
app="$stage/clipperZero.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -X Info.plist "$app/Contents/Info.plist"
cp -X Resources/fill.js "$app/Contents/Resources/fill.js"
cp -X docs/SHARING.md "$app/Contents/Resources/SHARING.txt"
swiftc -swift-version 5 -O -module-cache-path "$PWD/build/module-cache" Sources/*.swift -o "$app/Contents/MacOS/clipperZero"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto --noextattr --norsrc "$app" build/clipperZero.app
codesign --verify build/clipperZero.app
