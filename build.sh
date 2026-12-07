#!/bin/zsh
set -eu
cd "${0:A:h}"
mkdir -p build/module-cache
# Sign outside cloud-managed folders, which can add Finder metadata during signing.
stage=$(mktemp -d)
app="$stage/ClipShelf.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp -X Info.plist "$app/Contents/Info.plist"
cp -X Resources/fill.js "$app/Contents/Resources/fill.js"
swiftc -swift-version 5 -O -module-cache-path "$PWD/build/module-cache" Sources/*.swift -o "$app/Contents/MacOS/ClipShelf"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto --noextattr --norsrc "$app" build/ClipShelf.app
codesign --verify build/ClipShelf.app
