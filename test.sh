#!/bin/bash
set -euo pipefail
project_dir="$(cd "$(dirname "$0")" && pwd)"
build_dir="$project_dir/.build/checks"
mkdir -p "$build_dir/ModuleCache"
export CLANG_MODULE_CACHE_PATH="$build_dir/ModuleCache"
export FRAME_CHECK_ROOT="$build_dir/TestData"
xcrun swiftc -swift-version 5 -module-cache-path "$build_dir/ModuleCache" -g \
    -parse-as-library -emit-library -static -emit-module -module-name FrameCore \
    "$project_dir"/Sources/FrameCore/*.swift -emit-module-path "$build_dir/FrameCore.swiftmodule" -o "$build_dir/libFrameCore.a"
xcrun swiftc -swift-version 5 -module-cache-path "$build_dir/ModuleCache" -g \
    -I "$build_dir" -L "$build_dir" -lFrameCore "$project_dir/Tests/FrameCoreChecks/main.swift" -o "$build_dir/FrameCoreChecks"
"$build_dir/FrameCoreChecks"

xcrun swiftc -swift-version 5 -module-cache-path "$build_dir/ModuleCache" -g -parse-as-library \
    -I "$build_dir" -L "$build_dir" -lFrameCore \
    "$project_dir/Sources/Frame/AppModel.swift" "$project_dir/Sources/Frame/WebsiteController.swift" \
    "$project_dir/Sources/Frame/PlaybackEnhancements.swift" \
    "$project_dir/Tests/AppModelChecks/main.swift" -o "$build_dir/AppModelChecks"
"$build_dir/AppModelChecks"

node --check "$project_dir/Sources/Frame/Web/YouTubeShell.js"
node "$project_dir/Tests/shell.cjs"
