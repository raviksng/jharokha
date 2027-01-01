#!/bin/zsh
set -eu
cd "${0:A:h}/.."
mkdir -p .local
swiftc -O -target arm64-apple-macos15.0 -module-cache-path "$PWD/.local/cache" native/LocalVision.swift -Xlinker -sectcreate -Xlinker __TEXT -Xlinker __info_plist -Xlinker native/Info.plist -o .local/vision
bundle=".local/Jharokha Import.app"
mkdir -p "$bundle/Contents/MacOS"
cp .local/vision "$bundle/Contents/MacOS/vision"
cp native/Info.plist "$bundle/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundlePackageType string APPL" "$bundle/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleVersion string 1" "$bundle/Contents/Info.plist"
/usr/bin/codesign --force --sign - "$bundle"
