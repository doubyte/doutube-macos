#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")/../.." && pwd)"
probe_dir="$project_dir/.build/titlebar-probe"
app_dir="$probe_dir/CompactTitlebarProbe.app"
mkdir -p "$app_dir/Contents/MacOS" "$project_dir/.build/local/ModuleCache"
xcrun swiftc -parse-as-library -swift-version 5 -target arm64-apple-macosx14.0 \
    -module-cache-path "$project_dir/.build/local/ModuleCache" \
    "$project_dir/Prototypes/CompactTitlebar/Probe.swift" -o "$app_dir/Contents/MacOS/CompactTitlebarProbe"
cat > "$app_dir/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>CompactTitlebarProbe</string>
<key>CFBundleIdentifier</key><string>app.doutube.mac.prototypes.titlebar</string>
<key>CFBundleName</key><string>紧凑标题栏验证</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSMinimumSystemVersion</key><string>14.0</string>
<key>NSPrincipalClass</key><string>NSApplication</string>
</dict></plist>
PLIST
codesign --force --sign - --timestamp=none "$app_dir"
codesign --verify --strict "$app_dir"
