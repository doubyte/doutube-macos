#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")" && pwd)"
build_dir="$project_dir/.build/local"
output_dir="$project_dir/dist"
app_dir="$output_dir/DouTube.app"
mkdir -p "$build_dir/ModuleCache" "$output_dir"
export CLANG_MODULE_CACHE_PATH="$build_dir/ModuleCache"
# Direct swiftc avoids a SwiftPM/SQLite build-db I/O issue in managed workspaces.
# The Package.swift remains available for normal Xcode/SwiftPM development.
target_arch="${FRAME_TARGET_ARCH:-$(uname -m)}"
target="$target_arch-apple-macosx14.0"
xcrun swiftc -swift-version 5 -target "$target" -module-cache-path "$build_dir/ModuleCache" \
    -O -parse-as-library -emit-library -static -emit-module -module-name FrameCore \
    "$project_dir"/Sources/FrameCore/*.swift -emit-module-path "$build_dir/FrameCore.swiftmodule" -o "$build_dir/libFrameCore.a"
xcrun swiftc -swift-version 5 -target "$target" -module-cache-path "$build_dir/ModuleCache" \
    -O -parse-as-library -I "$build_dir" -L "$build_dir" -lFrameCore \
    "$project_dir"/Sources/Frame/*.swift -o "$build_dir/DouTube"
stage_root="$(mktemp -d "$build_dir/stage.XXXXXX")"
stage_app="$stage_root/DouTube.app"
mkdir -p "$stage_app/Contents/MacOS" "$stage_app/Contents/Resources"
cp "$build_dir/DouTube" "$stage_app/Contents/MacOS/DouTube"
cp "$project_dir/Resources/Info.plist" "$stage_app/Contents/Info.plist"

# Stamp unique build metadata to distinguish builds within the same marketing version.
short_version="$(/usr/libexec/PlistBuddy -c "Print :CFBundleShortVersionString" "$stage_app/Contents/Info.plist")"
base_build="$(/usr/libexec/PlistBuddy -c "Print :CFBundleVersion" "$stage_app/Contents/Info.plist")"
build_seq="${DOUTUBE_BUILD_NUMBER:-${GITHUB_RUN_NUMBER:-$(date +%y%m%d%H%M)}}"
git_sha="$(git -C "$project_dir" rev-parse --short=7 HEAD 2>/dev/null || echo local)"
full_build="${base_build}.${build_seq}"
/usr/libexec/PlistBuddy -c "Set :CFBundleVersion $full_build" "$stage_app/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :DouTubeBuildCommit string $git_sha" "$stage_app/Contents/Info.plist" 2>/dev/null || \
    /usr/libexec/PlistBuddy -c "Set :DouTubeBuildCommit $git_sha" "$stage_app/Contents/Info.plist"

cp -R "$project_dir/Sources/Frame/Web" "$stage_app/Contents/Resources/Web"
cp -R "$project_dir/Sources/Frame/Brand" "$stage_app/Contents/Resources/Brand"
if xcrun --find actool >/dev/null 2>&1 && [[ -d "$project_dir/Resources/AppIcon.icon" ]]; then
    xcrun actool "$project_dir/Resources/AppIcon.icon" \
        --compile "$stage_app/Contents/Resources" \
        --platform macosx --minimum-deployment-target 14.0 \
        --target-device mac --app-icon AppIcon \
        --output-partial-info-plist "$build_dir/assetcatalog_generated_info.plist" \
        --output-format human-readable-text
    /usr/libexec/PlistBuddy -c "Set :CFBundleIconFile AppIcon" "$stage_app/Contents/Info.plist"
    /usr/libexec/PlistBuddy -c "Add :CFBundleIconName string AppIcon" "$stage_app/Contents/Info.plist" 2>/dev/null || \
        /usr/libexec/PlistBuddy -c "Set :CFBundleIconName AppIcon" "$stage_app/Contents/Info.plist"
else
    cp "$project_dir/Resources/DouTubeIcon.icns" "$stage_app/Contents/Resources/DouTubeIcon.icns"
fi
/usr/bin/codesign --force --sign - --timestamp=none "$stage_app"
/usr/bin/codesign --verify --strict "$stage_app"
# Replace only after a complete signed bundle is ready, preventing stale 0.1 player resources.
if [[ -d "$app_dir" ]]; then mv "$app_dir" "$stage_root/PreviousDouTube.app"; fi
# Retire former product names while preserving the bundle ID and website store.
for previous_name in Frame YouTube; do
    if [[ -d "$output_dir/$previous_name.app" ]]; then mv "$output_dir/$previous_name.app" "$stage_root/Previous$previous_name.app"; fi
    if [[ -f "$output_dir/$previous_name.zip" ]]; then mv "$output_dir/$previous_name.zip" "$stage_root/Previous$previous_name.zip"; fi
done
mv "$stage_app" "$app_dir"
/usr/bin/ditto -c -k --sequesterRsrc --keepParent "$app_dir" "$output_dir/DouTube.zip"
(cd "$output_dir" && shasum -a 256 DouTube.zip > SHA256SUMS)
printf '\nVersion: %s (build %s · %s)\nApp: %s\nArchive: %s\n' "$short_version" "$full_build" "$git_sha" "$app_dir" "$output_dir/DouTube.zip"
