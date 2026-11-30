#!/bin/bash
set -euo pipefail
prototype_dir="$(cd "$(dirname "$0")" && pwd)"
project_dir="$(cd "$prototype_dir/../.." && pwd)"
app_dir="$project_dir/dist/WebKitBaseline.app"
mkdir -p "$app_dir/Contents/MacOS" "$project_dir/.build/baseline/ModuleCache"
xcrun swiftc -swift-version 5 -parse-as-library -target arm64-apple-macosx14.0 \
  -module-cache-path "$project_dir/.build/baseline/ModuleCache" \
  "$prototype_dir/main.swift" -o "$app_dir/Contents/MacOS/WebKitBaseline"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>WebKitBaseline</string>
<key>CFBundleIdentifier</key><string>app.doutube.mac.prototypes.webkit</string>
<key>CFBundleName</key><string>WebKit 原始对照</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSHighResolutionCapable</key><true/>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - --timestamp=none "$app_dir"
codesign --verify --deep --strict "$app_dir"
