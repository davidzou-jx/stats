#!/bin/sh
set -eu

# Builds Kit (Debug) and opens the widget horizontal tuner, which draws the
# CPU/RAM, network and sensors widgets with Kit's own code and your Stats
# settings. It reads Stats' preferences but never changes them or launches
# Stats. Export writes widget-metrics.json next to the tuner app.
#
# usage: Tests/run-widget-tuner.sh [build-dir] [-- tuner arguments]
repo="$(cd "$(dirname "$0")/.." && pwd)"
build_dir="/private/tmp/stats-widget-tuner"
if [ $# -gt 0 ] && [ "$1" != "--" ]; then
    build_dir="$1"
    shift
fi
[ "${1:-}" = "--" ] && shift

cd "$repo"
xcodebuild -project Stats.xcodeproj -scheme Kit -configuration Debug \
    -destination 'platform=macOS,arch=arm64' -derivedDataPath "$build_dir" build -quiet

products="$build_dir/Build/Products/Debug"
app="$build_dir/WidgetTuner.app"
mkdir -p "$app/Contents/MacOS"
plutil -create xml1 "$app/Contents/Info.plist"
plutil -insert CFBundleExecutable -string WidgetTuner "$app/Contents/Info.plist"
plutil -insert CFBundleIdentifier -string local.stats.widget-tuner "$app/Contents/Info.plist"
plutil -insert CFBundleName -string "Widget Tuner" "$app/Contents/Info.plist"
plutil -insert CFBundlePackageType -string APPL "$app/Contents/Info.plist"
plutil -insert NSHighResolutionCapable -bool YES "$app/Contents/Info.plist"
xcrun swiftc -parse-as-library -I Kit/lldb \
    -module-cache-path "$build_dir/ModuleCache.noindex" \
    -F "$products" -framework Kit \
    -Xlinker -rpath -Xlinker "$products" \
    Tests/WidgetTuner/main.swift -o "$app/Contents/MacOS/WidgetTuner"

if [ $# -gt 0 ]; then
    "$app/Contents/MacOS/WidgetTuner" "$@"
else
    open "$app"
fi
